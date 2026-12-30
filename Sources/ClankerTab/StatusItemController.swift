import AppKit
import SwiftUI

@MainActor
final class StatusItemController: NSObject, NSMenuDelegate {
    static let menuWidth: CGFloat = 340

    private let store: UsageStore
    private let statusItem: NSStatusItem
    private let menu: NSMenu
    private var settingsWC: SettingsWindowController?
    private var isTornDown = false

    init(store: UsageStore) {
        self.store = store
        self.statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        self.menu = NSMenu()
        super.init()

        menu.delegate = self
        menu.autoenablesItems = false
        statusItem.menu = menu

        configureButton()
    }

    func teardown() {
        guard !isTornDown else { return }
        isTornDown = true
        settingsWC?.close()
        settingsWC = nil
        menu.cancelTrackingWithoutAnimation()
        menu.removeAllItems()
        statusItem.menu = nil
        NSStatusBar.system.removeStatusItem(statusItem)
    }

    // MARK: - Status item button

    private func configureButton() {
        guard let button = statusItem.button else { return }
        button.image = Self.menuBarIcon()
        button.imagePosition = .imageOnly
        button.title = ""
    }

    private static func menuBarIcon() -> NSImage {
        let img = NSImage(systemSymbolName: "macmini", accessibilityDescription: "ClankerTab usage") ?? NSImage()
        img.size = NSSize(width: 16, height: 16)
        img.isTemplate = true
        return img
    }

    // MARK: - NSMenuDelegate

    func menuNeedsUpdate(_ menu: NSMenu) {
        rebuild(menu: menu)
    }

    func menuWillOpen(_ menu: NSMenu) {
        Task { await store.refresh() }
    }

    func menu(_ menu: NSMenu, willHighlight item: NSMenuItem?) {
        for menuItem in menu.items {
            let highlighted = menuItem == item && menuItem.isEnabled
            (menuItem.view as? MenuCardHighlighting)?.setHighlighted(highlighted)
        }
    }

    func menuDidClose(_ menu: NSMenu) {
        for item in menu.items {
            (item.view as? MenuCardHighlighting)?.setHighlighted(false)
        }
    }

    // MARK: - Menu construction

    private func rebuild(menu: NSMenu) {
        menu.removeAllItems()
        for (index, section) in AppSettings.menuSections().enumerated() {
            if index > 0 { menu.addItem(.separator()) }
            switch section.product {
            case .claude:
                rebuildClaude(menu: menu, snap: store.snapshot, gauges: section.gauges)
            case .codex:
                rebuildCodex(menu: menu, snap: store.codexSnapshot, gauges: section.gauges)
            }
        }
        addActionItems(to: menu)
    }

    private func rebuildClaude(menu: NSMenu, snap: UsageSnapshot, gauges: GaugeSelection) {
        let planLabel = snap.claudePlan ?? ""
        // Header
        menu.addItem(cardItem(HeaderCell(
            title: "Claude",
            lastUpdated: snap.lastUpdated == .distantPast ? Date() : snap.lastUpdated,
            planLabel: planLabel,
            statusLine: snap.webStatus.summary)))

        let connected = snap.web != nil
        guard snap.hasClaudeUsage else { return }
        if !connected {
            menu.addItem(cardItem(EmptyStateCell(message: "Estimated from local Claude Code activity")))
        }

        let start = menu.items.count
        if gauges.showsSession, !connected || snap.web?.sessionPercentUsed != nil {
            menu.addItem(cardItem(sessionCell(snap: snap)))
        }

        if gauges.showsWeekly, !connected || snap.web?.weeklyPercentUsed != nil {
            menu.addItem(cardItem(weeklyCell(snap: snap)))
        }
        if menu.items.count == start {
            menu.addItem(cardItem(EmptyStateCell(message: "Selected limit unavailable.")))
        }
    }

    private func rebuildCodex(menu: NSMenu, snap: CodexUsageSnapshot, gauges: GaugeSelection) {
        let planLabel = snap.usage?.planLabel ?? ""

        menu.addItem(cardItem(HeaderCell(
            title: "Codex",
            lastUpdated: snap.lastUpdated == .distantPast ? Date() : snap.lastUpdated,
            planLabel: planLabel,
            statusLine: snap.status.summary)))

        let windows = gauges.codexWindows(snap.usage)
        for window in windows {
            menu.addItem(cardItem(codexQuotaCell(window.quota, fallback: window.title)))
        }
        if windows.isEmpty {
            let message = snap.usage == nil ? "No usage limits available yet." : "Selected limit unavailable."
            menu.addItem(cardItem(EmptyStateCell(message: message)))
        }
    }

    private func addActionItems(to menu: NSMenu) {
        // Action items
        menu.addItem(.separator())
        menu.addItem(cardItem(ActionRowCell(title: "Refresh", iconSystemName: "arrow.clockwise", shortcut: nil, showsPressFeedback: true)) { [weak self] in
            self?.performMenuAction {
                self?.refreshAction(nil)
            }
        })

        menu.addItem(cardItem(ActionRowCell(title: "Settings", iconSystemName: "gearshape", shortcut: nil, showsPressFeedback: true)) { [weak self] in
            self?.performMenuAction {
                self?.openSettings(nil)
            }
        })

        menu.addItem(.separator())
        menu.addItem(cardItem(ActionRowCell(title: "Quit ClankerTab", iconSystemName: "power", shortcut: nil, showsPressFeedback: true)) { [weak self] in
            self?.performMenuAction {
                self?.quitGracefully()
            }
        })
    }

    private func sessionCell(snap: UsageSnapshot) -> QuotaSectionCell {
        // Prefer the live API number when we have it.
        if let p = snap.web?.sessionPercentUsed {
            let pct = Int(min(100, max(0, p)))
            return QuotaSectionCell(
                title: "5-hour",
                progress: p / 100,
                usedLabel: "\(pct)% used",
                resetLabel: snap.web?.sessionResetsAt.map { Format.resetLabel($0) },
                secondaryLeft: nil,
                secondaryRight: nil
            )
        }
        // Local fallback
        let used = snap.last5h.userPrompts
        let limit = AppSettings.estimatedSessionLimit(plan: snap.claudePlan)
        let progress = limit.map { Double(used) / Double($0) } ?? 0
        let pct = Int(min(100, max(0, progress * 100)))
        let resetAt = snap.last5h.oldestTimestamp.map { $0.addingTimeInterval(5 * 3600) }
        return QuotaSectionCell(
            title: "5-hour",
            progress: progress,
            usedLabel: limit != nil ? "\(pct)% used" : "\(used) messages",
            resetLabel: resetAt.map { Format.resetLabel($0) },
            secondaryLeft: nil,
            secondaryRight: nil
        )
    }

    private func weeklyCell(snap: UsageSnapshot) -> QuotaSectionCell {
        if let p = snap.web?.weeklyPercentUsed {
            let pct = Int(min(100, max(0, p)))
            return QuotaSectionCell(
                title: "Weekly",
                progress: p / 100,
                usedLabel: "\(pct)% used",
                resetLabel: snap.web?.weeklyResetsAt.map { Format.resetLabel($0) },
                secondaryLeft: nil,
                secondaryRight: nil
            )
        }
        let used = snap.thisWeek.userPrompts
        let limit = AppSettings.estimatedSessionLimit(plan: snap.claudePlan).map { $0 * 14 }
        let progress = limit.map { Double(used) / Double($0) } ?? 0
        let pct = Int(min(100, max(0, progress * 100)))
        let resetAt = snap.thisWeek.oldestTimestamp.map { $0.addingTimeInterval(7 * 24 * 3600) }
        return QuotaSectionCell(
            title: "Weekly",
            progress: progress,
            usedLabel: limit != nil ? "\(pct)% used" : "\(used) messages",
            resetLabel: resetAt.map { Format.resetLabel($0) },
            secondaryLeft: nil,
            secondaryRight: nil
        )
    }

    private func codexQuotaCell(_ quota: CodexQuotaData, fallback: String) -> QuotaSectionCell {
        let used = codexUsedPercent(for: quota)
        return QuotaSectionCell(
            title: codexTitle(for: quota, fallback: fallback),
            progress: Double(used) / 100,
            usedLabel: "\(used)% used",
            resetLabel: quota.resetsAt.map { Format.resetLabel($0) },
            secondaryLeft: nil,
            secondaryRight: nil
        )
    }

    private func codexTitle(for quota: CodexQuotaData, fallback: String) -> String {
        switch quota.windowMinutes {
        case 300:
            return "5-hour"
        case 10_080:
            return "Weekly"
        case let minutes? where minutes < 60:
            return "\(minutes)m"
        case let minutes? where minutes % 1_440 == 0:
            return "\(minutes / 1_440)d"
        case let minutes? where minutes % 60 == 0:
            return "\(minutes / 60)h"
        default:
            return fallback
        }
    }

    private func codexUsedPercent(for quota: CodexQuotaData) -> Int {
        Int(min(100, max(0, quota.percentUsed)))
    }

    private func cardItem<V: View>(_ view: V, onClick: (() -> Void)? = nil) -> NSMenuItem {
        let highlightState = MenuCardHighlightState()
        let wrapped = MenuCardSectionContainerView(highlightState: highlightState) { view }
        let hosting = MenuCardItemHostingView(rootView: wrapped, highlightState: highlightState, onClick: onClick)
        let height = max(1, ceil(hosting.measuredHeight(width: Self.menuWidth) + 2))
        hosting.frame = NSRect(origin: .zero, size: NSSize(width: Self.menuWidth, height: height))
        let item = NSMenuItem()
        item.view = hosting
        item.isEnabled = true
        return item
    }

    // MARK: - Actions

    private func performMenuAction(_ action: @MainActor @escaping @Sendable () -> Void) {
        menuDidClose(menu)
        menu.cancelTrackingWithoutAnimation()
        Task { @MainActor in action() }
    }

    @objc private func refreshAction(_ sender: Any?) {
        Task { await store.refresh() }
    }

    @objc private func openSettings(_ sender: Any?) {
        if settingsWC == nil {
            settingsWC = SettingsWindowController(store: store)
        }
        settingsWC?.show()
    }

    private func quitGracefully() {
        settingsWC?.close()
        settingsWC = nil
        NSApplication.shared.terminate(nil)
    }
}
