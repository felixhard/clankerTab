import SwiftUI

// MARK: - Header

struct HeaderCell: View {
    @Environment(\.menuItemHighlighted) private var highlighted: Bool
    let title: String
    let lastUpdated: Date
    let planLabel: String
    let statusLine: String

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack(alignment: .firstTextBaseline) {
                Text(title)
                    .font(.system(size: 18, weight: .bold))
                    .foregroundStyle(MenuHighlightStyle.primary(highlighted))
                Spacer()
                Text(planLabel)
                    .font(.system(size: 13))
                    .foregroundStyle(MenuHighlightStyle.secondary(highlighted))
            }
            HStack(spacing: 6) {
                Text(Format.lastUpdateLabel(lastUpdated))
                Text("·")
                Text(statusLine)
            }
            .font(.system(size: 12))
            .foregroundStyle(MenuHighlightStyle.secondary(highlighted))
        }
        .padding(.horizontal, 14)
        .padding(.top, 12)
        .padding(.bottom, 8)
    }
}

// MARK: - Product tabs

struct ProductTabsCell: View {
    @Environment(\.menuItemHighlighted) private var highlighted: Bool
    let selected: UsageProduct
    let products: [UsageProduct]
    let select: (UsageProduct) -> Void

    var body: some View {
        HStack(spacing: 4) {
            ForEach(products) { product in
                tabButton(product)
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 8)
    }

    private func tabButton(_ product: UsageProduct) -> some View {
        Button {
            select(product)
        } label: {
            Text(product.title)
                .font(.system(size: 13, weight: selected == product ? .semibold : .regular))
                .foregroundStyle(selected == product ? Color.white : MenuHighlightStyle.primary(highlighted))
                .frame(maxWidth: .infinity)
                .padding(.vertical, 5)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .background {
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .fill(selected == product ? Color.accentColor : Color(nsColor: .separatorColor).opacity(0.35))
        }
    }
}

// MARK: - Action row

struct ActionRowCell: View {
    @Environment(\.menuItemHighlighted) private var highlighted: Bool
    let title: String
    let iconSystemName: String?
    let shortcut: String?
    let showsPressFeedback: Bool

    init(title: String, iconSystemName: String? = nil, shortcut: String?, showsPressFeedback: Bool = false) {
        self.title = title
        self.iconSystemName = iconSystemName
        self.shortcut = shortcut
        self.showsPressFeedback = showsPressFeedback
    }

    var body: some View {
        let feedbackHighlighted = showsPressFeedback && highlighted

        HStack(alignment: .center, spacing: 8) {
            if let iconSystemName {
                Image(systemName: iconSystemName)
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(MenuHighlightStyle.actionSecondary(feedbackHighlighted))
                    .frame(width: 16)
            }
            Text(title)
                .font(.system(size: 13))
                .foregroundStyle(MenuHighlightStyle.actionPrimary(feedbackHighlighted))
            Spacer()
            if let shortcut {
                Text(shortcut)
                    .font(.system(size: 12))
                    .foregroundStyle(MenuHighlightStyle.actionSecondary(feedbackHighlighted))
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 7)
        .contentShape(Rectangle())
        .background {
            RoundedRectangle(cornerRadius: 5, style: .continuous)
                .fill(MenuHighlightStyle.actionSelectionBackground(feedbackHighlighted))
                .padding(.horizontal, 6)
                .padding(.vertical, 1)
        }
    }
}

// MARK: - Quota section (title + bar + stats lines)

struct QuotaSectionCell: View {
    @Environment(\.menuItemHighlighted) private var highlighted: Bool
    let title: String
    /// 0…1
    let progress: Double
    let usedLabel: String
    let resetLabel: String?
    let secondaryLeft: String?
    let secondaryRight: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title)
                .font(.system(size: 16, weight: .semibold))
                .foregroundStyle(MenuHighlightStyle.primary(highlighted))
                .padding(.top, 4)
            QuotaBar(progress: progress)
                .frame(height: 6)
            HStack(alignment: .firstTextBaseline) {
                Text(usedLabel)
                    .font(.system(size: 13))
                    .foregroundStyle(MenuHighlightStyle.primary(highlighted))
                Spacer()
                if let r = resetLabel {
                    Text(r)
                        .font(.system(size: 13))
                        .foregroundStyle(MenuHighlightStyle.secondary(highlighted))
                }
            }
            if secondaryLeft != nil || secondaryRight != nil {
                HStack(alignment: .firstTextBaseline) {
                    if let l = secondaryLeft {
                        Text(l)
                            .font(.system(size: 13))
                            .foregroundStyle(MenuHighlightStyle.primary(highlighted))
                    }
                    Spacer()
                    if let r = secondaryRight {
                        Text(r)
                            .font(.system(size: 13))
                            .foregroundStyle(MenuHighlightStyle.secondary(highlighted))
                    }
                }
            }
        }
        .padding(.horizontal, 14)
        .padding(.bottom, 6)
    }
}

// MARK: - Bar

private struct QuotaBar: View {
    let progress: Double

    /// Saturated blue that reads well on dark menu chrome.
    private static let fillColor = Color(red: 0.30, green: 0.62, blue: 1.00)
    private static let trackColor = Color.white.opacity(0.10)

    var body: some View {
        GeometryReader { geo in
            ZStack(alignment: .leading) {
                Capsule()
                    .fill(Self.trackColor)
                Capsule()
                    .fill(Self.fillColor)
                    .frame(width: max(0, geo.size.width * min(1, max(0, progress))))
            }
        }
    }
}

// MARK: - Empty state

struct EmptyStateCell: View {
    @Environment(\.menuItemHighlighted) private var highlighted: Bool
    let message: String

    var body: some View {
        HStack {
            Text(message)
                .font(.system(size: 12))
                .foregroundStyle(MenuHighlightStyle.secondary(highlighted))
            Spacer()
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 6)
    }
}
