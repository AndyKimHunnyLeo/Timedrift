import SwiftUI

struct TopSitesView: View {
    let sites: [DomainUsage]
    let categories: [Category]

    var body: some View {
        VStack(alignment: .leading, spacing: DS.Spacing.md) {
            SectionHeader("Top Sites") {
                if !sites.isEmpty { CountPill(value: sites.count) }
            }

            if sites.isEmpty {
                emptyState
            } else {
                VStack(spacing: 2) {
                    ForEach(sites) { site in
                        row(for: site)
                    }
                }
            }
        }
    }

    private var emptyState: some View {
        HStack(spacing: DS.Spacing.sm) {
            Image(systemName: "safari")
                .foregroundStyle(.secondary)
            Text("No browser activity yet.")
                .foregroundStyle(.secondary)
                .font(.callout)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.vertical, DS.Spacing.md)
    }

    private func row(for site: DomainUsage) -> some View {
        let category = categories.first(where: { $0.id == site.categoryId })
        let totalMax = sites.first?.seconds ?? 1
        let fraction = site.seconds / max(totalMax, 1)
        let color = Color(hex: category?.color ?? "#9E9E9E")
        let label = category?.displayName ?? "—"

        return RankingRow(
            name: site.domain,
            categoryColor: color,
            categoryLabel: label,
            seconds: site.seconds,
            fraction: fraction
        ) {
            FaviconBadge(letter: faviconLetter(for: site.domain), color: color)
        }
    }

    private func faviconLetter(for domain: String) -> String {
        String(domain.first ?? "?").uppercased()
    }
}

private struct FaviconBadge: View {
    let letter: String
    let color: Color

    var body: some View {
        Circle()
            .fill(color)
            .frame(width: 20, height: 20)
            .overlay(
                Text(letter)
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundStyle(.white)
            )
    }
}
