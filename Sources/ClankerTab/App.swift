import AppKit

@main
struct ClankerTabAppLauncher {
    static func main() {
        // Retire the app-owned session cache from the old browser integration.
        let legacyCache = URL.applicationSupportDirectory.appending(path: "ClankerTab/session.txt")
        _ = unlink(legacyCache.path)
        AppSettings.registerDefaults()
        let app = NSApplication.shared
        let delegate = AppDelegate()
        app.delegate = delegate
        app.run()
    }
}

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    let store = UsageStore()
    var statusController: StatusItemController?
    private var defaultsObserver: NSObjectProtocol?

    func applicationDidFinishLaunching(_ notification: Notification) {
        let interval = max(15, AppSettings.refreshInterval)
        store.start(intervalSeconds: TimeInterval(interval))
        statusController = StatusItemController(store: store)

        defaultsObserver = NotificationCenter.default.addObserver(
            forName: UserDefaults.didChangeNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor [weak self] in
                guard let self else { return }
                let i = max(15, AppSettings.refreshInterval)
                self.store.updateInterval(TimeInterval(i))
            }
        }
    }

    func applicationWillTerminate(_ notification: Notification) {
        if let defaultsObserver {
            NotificationCenter.default.removeObserver(defaultsObserver)
        }
        defaultsObserver = nil
        store.stop()
        statusController?.teardown()
        statusController = nil
    }
}
