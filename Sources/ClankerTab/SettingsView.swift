import SwiftUI
import ServiceManagement

struct SettingsView: View {
    let store: UsageStore
    @State private var connection: WebStatus = .notFetched
    @State private var signingIn = false
    @State private var signInFailed = false
    @AppStorage(AppSettings.refreshIntervalKey) private var refreshInterval: Int = AppSettings.refreshIntervalDefault
    @AppStorage(AppSettings.claudeVisibleKey)   private var showClaude: Bool = AppSettings.providerVisibleDefault
    @AppStorage(AppSettings.codexVisibleKey)    private var showCodex: Bool = AppSettings.providerVisibleDefault

    @AppStorage(AppSettings.claudeGaugesKey) private var claudeGauges: GaugeSelection = .both
    @AppStorage(AppSettings.codexGaugesKey) private var codexGauges: GaugeSelection = .both

    @State private var launchAtLogin: Bool = SMAppService.mainApp.status == .enabled

    var body: some View {
        Form {
            Section("Accounts") {
                LabeledContent("Claude Code") {
                    if signingIn {
                        Text("Signing in…").foregroundStyle(.secondary)
                    } else {
                        switch connection {
                        case .notFetched:
                            ProgressView().controlSize(.small)
                        case .unauthorized:
                            Button("Sign in") { signIn() }
                        case .missingCLI:
                            Link("Install", destination: URL(string: "https://code.claude.com/docs/en/setup")!)
                        case .error:
                            Button("Retry") { Task { await checkConnection() } }
                        case .ok, .waiting:
                            Label("Connected", systemImage: "checkmark.circle.fill")
                                .foregroundStyle(.secondary)
                        }
                    }
                }
            }

            Section("Usage gauges") {
                providerRow(.claude, gauges: $claudeGauges)
                providerRow(.codex, gauges: $codexGauges)
            }

            Section("Menu bar") {
                Picker("Refresh interval", selection: $refreshInterval) {
                    Text("30 seconds").tag(30)
                    Text("1 minute").tag(60)
                    Text("2 minutes").tag(120)
                    Text("5 minutes").tag(300)
                    Text("15 minutes").tag(900)
                }
            }

            Section("Startup") {
                Toggle("Launch at login", isOn: $launchAtLogin)
                    .onChange(of: launchAtLogin) { _, newValue in
                        do {
                            if newValue { try SMAppService.mainApp.register() }
                            else { try SMAppService.mainApp.unregister() }
                        } catch {
                            launchAtLogin = SMAppService.mainApp.status == .enabled
                        }
                    }
            }

        }
        .formStyle(.grouped)
        .toggleStyle(.switch)
        .frame(width: 440, height: 414)
        .onReceive(NotificationCenter.default.publisher(for: NSWindow.didBecomeKeyNotification)) { _ in
            guard !signingIn else { return }
            Task { await checkConnection() }
        }
        .task { await checkConnection() }
        .alert("Claude sign-in didn’t finish", isPresented: $signInFailed) {
            Button("OK") {}
        } message: {
            Text("Try again or run claude auth login in Terminal.")
        }
    }

    private func checkConnection() async {
        connection = await ClaudeSession.fetchUsage().status
    }

    private func signIn() {
        guard let cli = ClaudeSession.executable else { connection = .missingCLI; return }
        signingIn = true
        Task {
            defer { signingIn = false }
            do {
                _ = try await ClaudeSession.run(cli, login: true)
            } catch {
                signInFailed = true
            }
            await checkConnection()
            await store.refresh()
        }
    }

    private func providerRow(_ product: UsageProduct, gauges: Binding<GaugeSelection>) -> some View {
        let visible = providerVisibleBinding(product)
        return HStack(spacing: 14) {
            Text(product.title)
            Spacer()
            Picker("\(product.title) limits", selection: gauges) {
                Text("5-hour").tag(GaugeSelection.session)
                Text("Weekly").tag(GaugeSelection.weekly)
                Text("Both").tag(GaugeSelection.both)
            }
            .labelsHidden()
            .pickerStyle(.segmented)
            .frame(width: 212)
            .disabled(!visible.wrappedValue)
            Toggle("Show \(product.title)", isOn: visible)
                .labelsHidden()
                .disabled(visible.wrappedValue && !(showClaude && showCodex))
        }
    }

    private func providerVisibleBinding(_ product: UsageProduct) -> Binding<Bool> {
        Binding {
            switch product {
            case .claude: return showClaude
            case .codex:  return showCodex
            }
        } set: { newValue in
            AppSettings.setProductVisible(newValue, for: product)
            showClaude = AppSettings.isProductVisible(.claude)
            showCodex = AppSettings.isProductVisible(.codex)
            if newValue { Task { await store.refresh() } }
        }
    }
}
