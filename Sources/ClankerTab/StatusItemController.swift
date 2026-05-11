import AppKit
import SwiftUI
import Combine

@MainActor
final class StatusItemController: NSObject, NSMenuDelegate {
    static let menuWidth: CGFloat = 340

    private let store: UsageStore
    private let statusItem: NSStatusItem
    private let menu: NSMenu
    private var cancellables = Set<AnyCancellable>()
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
        observeStore()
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

    private func observeStore() {}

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
        let visibleProducts = AppSettings.visibleProducts
        var selectedProduct = AppSettings.selectedProduct
        if !visibleProducts.contains(selectedProduct), let firstVisibleProduct = visibleProducts.first {
            selectedProduct = firstVisibleProduct
            AppSettings.selectedProduct = firstVisibleProduct
        }
        let snap = store.snapshot
        let codexSnap = store.codexSnapshot

        if visibleProducts.count > 1 {
            menu.addItem(cardItem(ProductTabsCell(selected: selectedProduct, products: visibleProducts) { [weak self] product in
                AppSettings.selectedProduct = product
                self?.rebuild(menu: menu)
            }))
        }

        switch selectedProduct {
        case .claude:
            rebuildClaude(menu: menu, snap: snap)
        case .codex:
            rebuildCodex(menu: menu, snap: codexSnap)
        }

        addActionItems(to: menu)
    }

    private func rebuildClaude(menu: NSMenu, snap: UsageSnapshot) {
        let planLabel = snap.web?.planLabel ?? AppSettings.planTier.shortLabel

        // Header
        menu.addItem(cardItem(HeaderCell(
            title: "Claude",
            lastUpdated: snap.lastUpdated == .distantPast ? Date() : snap.lastUpdated,
            planLabel: planLabel,
            statusLine: snap.webStatus.summary)))

        // Session (5h)
        menu.addItem(cardItem(sessionCell(snap: snap)))

        // Weekly
        menu.addItem(cardItem(weeklyCell(snap: snap)))

        // Designs (only when API exposes it)
        if let designsCell = designsCell(snap: snap) {
            menu.addItem(cardItem(designsCell))
        }
    }

    private func rebuildCodex(menu: NSMenu, snap: CodexUsageSnapshot) {
        let planLabel = snap.usage?.planLabel ?? "Codex"

        menu.addItem(cardItem(HeaderCell(
            title: "Codex",
            lastUpdated: snap.lastUpdated == .distantPast ? Date() : snap.lastUpdated,
            planLabel: planLabel,
            statusLine: snap.status.summary)))

        menu.addItem(cardItem(codexSessionCell(snap: snap)))
        menu.addItem(cardItem(codexWeeklyCell(snap: snap)))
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
                title: "Session",
                progress: p / 100,
                usedLabel: "\(pct)% used",
                resetLabel: snap.web?.sessionResetsAt.map { Format.resetLabel($0) },
                secondaryLeft: nil,
                secondaryRight: nil
            )
        }
        // Local fallback
        let used = snap.last5h.userPrompts
        let limit = AppSettings.messagesPer5hLimit
        let progress = limit.map { Double(used) / Double($0) } ?? 0
        let pct = Int(min(100, max(0, progress * 100)))
        let resetAt = snap.last5h.oldestTimestamp.map { $0.addingTimeInterval(5 * 3600) }
        return QuotaSectionCell(
            title: "Session",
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
        let limit = AppSettings.messagesPerWeekLimit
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

    private func designsCell(snap: UsageSnapshot) -> QuotaSectionCell? {
        guard let web = snap.web, web.designAvailable else { return nil }
        let p = web.designPercentUsed ?? 0
        let pct = Int(min(100, max(0, p)))
        return QuotaSectionCell(
            title: "Designs",
            progress: p / 100,
            usedLabel: "\(pct)% used",
            resetLabel: web.designResetsAt.map { Format.resetLabel($0) },
            secondaryLeft: nil,
            secondaryRight: nil
        )
    }

    private func codexSessionCell(snap: CodexUsageSnapshot) -> QuotaSectionCell {
        guard let quota = snap.usage?.primary else {
            return QuotaSectionCell(
                title: "Session",
                progress: 0,
                usedLabel: "No limit snapshot",
                resetLabel: nil,
                secondaryLeft: "Run Codex once",
                secondaryRight: nil
            )
        }

        let used = codexUsedPercent(for: quota)
        return QuotaSectionCell(
            title: codexTitle(for: quota, fallback: "Session"),
            progress: Double(used) / 100,
            usedLabel: "\(used)% used",
            resetLabel: quota.resetsAt.map { Format.resetLabel($0) },
            secondaryLeft: nil,
            secondaryRight: nil
        )
    }

    private func codexWeeklyCell(snap: CodexUsageSnapshot) -> QuotaSectionCell {
        guard let quota = snap.usage?.secondary else {
            return QuotaSectionCell(
                title: "Weekly",
                progress: 0,
                usedLabel: "No limit snapshot",
                resetLabel: nil,
                secondaryLeft: "Run Codex once",
                secondaryRight: nil
            )
        }

        let used = codexUsedPercent(for: quota)
        return QuotaSectionCell(
            title: codexTitle(for: quota, fallback: "Weekly"),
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
            return "Session"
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
            settingsWC = SettingsWindowController()
        }
        settingsWC?.show()
    }

    private func quitGracefully() {
        settingsWC?.close()
        settingsWC = nil
        NSApplication.shared.terminate(nil)
    }
}
