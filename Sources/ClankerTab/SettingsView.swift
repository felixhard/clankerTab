import SwiftUI
import ServiceManagement

struct SettingsView: View {
    @AppStorage(AppSettings.refreshIntervalKey) private var refreshInterval: Int = AppSettings.refreshIntervalDefault
    @AppStorage(AppSettings.menuBarFormatKey)   private var menuBarFormatRaw: String = AppSettings.menuBarFormatDefault.rawValue
    @AppStorage(AppSettings.claudeVisibleKey)   private var showClaude: Bool = AppSettings.providerVisibleDefault
    @AppStorage(AppSettings.codexVisibleKey)    private var showCodex: Bool = AppSettings.providerVisibleDefault

    @State private var launchAtLogin: Bool = SMAppService.mainApp.status == .enabled

    var onClose: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Text("Settings")
                    .font(.system(size: 13, weight: .semibold))
                Spacer()
                Button { onClose() } label: { Image(systemName: "xmark.circle.fill") }
                    .buttonStyle(.borderless)
            }
            Divider()

            section("Providers") {
                VStack(alignment: .leading, spacing: 6) {
                    Toggle("Claude", isOn: providerVisibleBinding(.claude))
                        .toggleStyle(.checkbox)
                        .disabled(showClaude && !showCodex)
                    Toggle("Codex", isOn: providerVisibleBinding(.codex))
                        .toggleStyle(.checkbox)
                        .disabled(showCodex && !showClaude)
                }
            }

            section("Menu Bar") {
                Picker("Show", selection: $menuBarFormatRaw) {
                    ForEach(MenuBarFormat.allCases) { fmt in
                        Text(fmt.label).tag(fmt.rawValue)
                    }
                }
            }

            section("Refresh") {
                Picker("Interval", selection: $refreshInterval) {
                    Text("30 seconds").tag(30)
                    Text("1 minute").tag(60)
                    Text("2 minutes").tag(120)
                    Text("5 minutes").tag(300)
                    Text("15 minutes").tag(900)
                }
            }

            section("Startup") {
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

            Spacer(minLength: 0)
        }
        .padding(14)
        .frame(width: 360, height: 380)
    }

    @ViewBuilder
    private func section<Content: View>(_ title: String, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title.uppercased())
                .font(.system(size: 9, weight: .semibold))
                .foregroundStyle(.secondary)
                .tracking(0.5)
            content()
                .pickerStyle(.menu)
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
        }
    }
}
