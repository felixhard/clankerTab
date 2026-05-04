import AppKit
import SwiftUI

// MARK: - Highlight protocol & state

@MainActor
protocol MenuCardHighlighting: AnyObject {
    func setHighlighted(_ highlighted: Bool)
}

@MainActor
protocol MenuCardMeasuring: AnyObject {
    func measuredHeight(width: CGFloat) -> CGFloat
}

@MainActor
@Observable
final class MenuCardHighlightState {
    var isHighlighted = false
}

// MARK: - SwiftUI environment for highlight

private struct MenuItemHighlightedKey: EnvironmentKey {
    static let defaultValue: Bool = false
}

extension EnvironmentValues {
    var menuItemHighlighted: Bool {
        get { self[MenuItemHighlightedKey.self] }
        set { self[MenuItemHighlightedKey.self] = newValue }
    }
}

enum MenuHighlightStyle {
    static func primary(_: Bool) -> Color {
        Color(nsColor: .labelColor)
    }
    static func secondary(_: Bool) -> Color {
        Color(nsColor: .secondaryLabelColor)
    }
    static func selectionBackground(_: Bool) -> Color {
        Color.clear
    }
    static func actionPrimary(_ highlighted: Bool) -> Color {
        highlighted ? Color(nsColor: .selectedMenuItemTextColor) : Color(nsColor: .labelColor)
    }
    static func actionSecondary(_ highlighted: Bool) -> Color {
        highlighted ? Color(nsColor: .selectedMenuItemTextColor).opacity(0.85) : Color(nsColor: .secondaryLabelColor)
    }
    static func actionSelectionBackground(_ highlighted: Bool) -> Color {
        highlighted ? Color(nsColor: .selectedContentBackgroundColor) : Color.clear
    }
}

// MARK: - NSHostingView subclasses

/// Hosting view for non-interactive section content (vibrancy passes through).
final class MenuHostingView<Content: View>: NSHostingView<Content> {
    override var allowsVibrancy: Bool { true }
}

/// Hosting view for an item with its own highlight state. Optionally clickable.
@MainActor
final class MenuCardItemHostingView<Content: View>: NSHostingView<Content>, MenuCardHighlighting, MenuCardMeasuring {
    private let highlightState: MenuCardHighlightState
    private let onClick: (() -> Void)?

    override var allowsVibrancy: Bool { true }

    override var intrinsicContentSize: NSSize {
        let size = super.intrinsicContentSize
        guard self.frame.width > 0 else { return size }
        return NSSize(width: self.frame.width, height: size.height)
    }

    init(rootView: Content, highlightState: MenuCardHighlightState, onClick: (() -> Void)? = nil) {
        self.highlightState = highlightState
        self.onClick = onClick
        super.init(rootView: rootView)
        if onClick != nil {
            let recognizer = NSClickGestureRecognizer(target: self, action: #selector(handlePrimaryClick(_:)))
            recognizer.buttonMask = 0x1
            self.addGestureRecognizer(recognizer)
        }
    }

    required init(rootView: Content) {
        self.highlightState = MenuCardHighlightState()
        self.onClick = nil
        super.init(rootView: rootView)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    @objc private func handlePrimaryClick(_ recognizer: NSClickGestureRecognizer) {
        guard recognizer.state == .ended else { return }
        onClick?()
    }

    func measuredHeight(width: CGFloat) -> CGFloat {
        let controller = NSHostingController(rootView: self.rootView)
        let measured = controller.sizeThatFits(in: CGSize(width: width, height: .greatestFiniteMagnitude))
        return measured.height
    }

    func setHighlighted(_ highlighted: Bool) {
        guard highlightState.isHighlighted != highlighted else { return }
        highlightState.isHighlighted = highlighted
    }
}

// MARK: - Container view that paints the highlight

struct MenuCardSectionContainerView<Content: View>: View {
    @Bindable var highlightState: MenuCardHighlightState
    @ViewBuilder let content: () -> Content

    var body: some View {
        content()
            .environment(\.menuItemHighlighted, highlightState.isHighlighted)
            .foregroundStyle(MenuHighlightStyle.primary(highlightState.isHighlighted))
            .background(alignment: .topLeading) {
                if highlightState.isHighlighted {
                    RoundedRectangle(cornerRadius: 5, style: .continuous)
                        .fill(MenuHighlightStyle.selectionBackground(true))
                        .padding(.horizontal, 6)
                        .padding(.vertical, 1)
                }
            }
    }
}
