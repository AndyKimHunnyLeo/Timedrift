import SwiftUI
import AppKit

/// Centralized spacing / radius / typography / surface tokens used across
/// every Timedrift view. Keeping them here makes it cheap to tune the
/// look-and-feel of the whole app from a single file.
///
/// Note: `Color(hex:)` and `formatDuration(_:)` live in TodaySummaryView.swift
/// because they predate this file. Do not redeclare them here.
enum DS {

    // MARK: Spacing
    enum Spacing {
        static let xs: CGFloat = 4
        static let sm: CGFloat = 8
        static let md: CGFloat = 12
        static let lg: CGFloat = 16
        static let xl: CGFloat = 24
        static let xxl: CGFloat = 32
    }

    // MARK: Radius
    enum Radius {
        static let sm: CGFloat = 6
        static let md: CGFloat = 10
        static let lg: CGFloat = 14
    }

    // MARK: Surfaces
    enum Surface {
        static var card: Color { Color(nsColor: .controlBackgroundColor) }
        static var muted: Color { Color.secondary.opacity(0.06) }
        static var hover: Color { Color.secondary.opacity(0.08) }
        static var rowHover: Color { Color.secondary.opacity(0.05) }
        static var divider: Color { Color.secondary.opacity(0.15) }
    }
}

// MARK: - Typography helpers (Font extension)

extension Font {
    /// H2-style section header used at the top of dashboard/settings sections.
    static var sectionTitle: Font {
        .system(.title3, design: .default).weight(.semibold)
    }

    /// Big numerical value shown inside summary cards (e.g. "2h 14m").
    static var cardValue: Font {
        .system(size: 28, weight: .semibold, design: .rounded)
    }

    /// Caption above a card value (e.g. category name, label).
    static var cardLabel: Font {
        .system(.caption, design: .default).weight(.semibold)
    }

    /// Primary row text (app name, domain).
    static var rowPrimary: Font {
        .system(.callout, design: .default).weight(.medium)
    }

    /// Secondary row text (bundle ID, hints).
    static var rowSecondary: Font {
        .system(.caption, design: .default)
    }

    /// Monospaced digit style used for durations.
    static var monoDigits: Font {
        .system(.callout, design: .rounded).monospacedDigit()
    }
}

// MARK: - View modifiers

struct SectionTitleStyle: ViewModifier {
    func body(content: Content) -> some View {
        content
            .font(.sectionTitle)
            .foregroundStyle(.primary)
    }
}

extension View {
    func sectionTitleStyle() -> some View { modifier(SectionTitleStyle()) }
}

// MARK: - Reusable section header

/// Section header for the dashboard. Renders a title (optionally with a
/// trailing accessory such as a count pill) followed by a thin divider.
struct SectionHeader<Trailing: View>: View {
    let title: String
    @ViewBuilder var trailing: () -> Trailing

    init(_ title: String, @ViewBuilder trailing: @escaping () -> Trailing = { EmptyView() }) {
        self.title = title
        self.trailing = trailing
    }

    var body: some View {
        VStack(alignment: .leading, spacing: DS.Spacing.sm) {
            HStack(alignment: .firstTextBaseline) {
                Text(title).sectionTitleStyle()
                Spacer()
                trailing()
            }
            Rectangle()
                .fill(DS.Surface.divider)
                .frame(height: 1)
        }
    }
}

/// Small pill used next to section headers to show a count.
struct CountPill: View {
    let value: Int

    var body: some View {
        Text("\(value)")
            .font(.caption.weight(.semibold))
            .monospacedDigit()
            .padding(.horizontal, 8)
            .padding(.vertical, 2)
            .background(Color.secondary.opacity(0.15))
            .clipShape(Capsule())
            .foregroundStyle(.secondary)
    }
}

// MARK: - Settings helpers

/// Standardized header used at the top of each Settings tab.
struct SettingsHeader: View {
    let title: String
    let subtitle: String?

    init(_ title: String, subtitle: String? = nil) {
        self.title = title
        self.subtitle = subtitle
    }

    var body: some View {
        VStack(alignment: .leading, spacing: DS.Spacing.xs) {
            Text(title).font(.title3.weight(.semibold))
            if let subtitle, !subtitle.isEmpty {
                Text(subtitle)
                    .font(.callout)
                    .foregroundStyle(.secondary)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.bottom, DS.Spacing.md)
    }
}
