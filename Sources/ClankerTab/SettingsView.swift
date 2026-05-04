import SwiftUI
import ServiceManagement

struct SettingsView: View {
    @AppStorage(AppSettings.refreshIntervalKey) private var refreshInterval: Int = AppSettings.refreshIntervalDefault
    @AppStorage(AppSettings.menuBarFormatKey)   private var menuBarFormatRaw: String = AppSettings.menuBarFormatDefault.rawValue
    @AppStorage(AppSettings.planTierKey)        private var planTierRaw: String = AppSettings.planTierDefault.rawValue
    @AppStorage(AppSettings.customLimitKey)     private var customLimit: Int = AppSettings.customLimitDefault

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

            section("Menu Bar") {
                Picker("Show", selection: $menuBarFormatRaw) {
                    ForEach(MenuBarFormat.allCases) { fmt in
                        Text(fmt.label).tag(fmt.rawValue)
                    }
                }
            }

            section("Plan") {
                Picker("Tier", selection: $planTierRaw) {
                    ForEach(PlanTier.allCases) { t in
                        Text(t.rawValue).tag(t.rawValue)
                    }
                }
                if planTierRaw == PlanTier.custom.rawValue {
                    HStack {
                        Text("Messages / 5h limit")
                        Spacer()
                        TextField("", value: $customLimit, format: .number)
                            .frame(width: 80)
                            .textFieldStyle(.roundedBorder)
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
}
