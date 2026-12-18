import SwiftUI

/// Hält die langlebigen Manager und verdrahtet Start und sauberes Beenden.
@MainActor
final class AppEnvironment: ObservableObject {
    let settings = AppSettings.shared
    let log = LogStore()
    let store = CameraStore()
    let network = NetworkHelper()
    let health = HealthMonitor()
    let loginItem = LoginItemManager()
    let bridge: BridgeController
    let keystone: KeystoneController

    init() {
        bridge = BridgeController(store: store, log: log, settings: settings, network: network)
        keystone = KeystoneController(log: log, settings: settings)
    }

    func bootstrap() {
        health.start(store: store)
        keystone.start()
        if settings.autoStart { bridge.start() }
    }

    func shutdown() { bridge.terminateNow() }
}

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    let env = AppEnvironment()

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.accessory) // kein Dock-Symbol (auch per LSUIElement)
        env.bootstrap()
    }

    func applicationWillTerminate(_ notification: Notification) { env.shutdown() }
}

@main
struct CameraBridgeApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var delegate

    var body: some Scene {
        let env = delegate.env

        MenuBarExtra {
            MenuContentView()
                .environmentObject(env.settings)
                .environmentObject(env.store)
                .environmentObject(env.bridge)
                .environmentObject(env.health)
                .environmentObject(env.network)
                .environmentObject(env.loginItem)
                .environmentObject(env.keystone)
        } label: {
            MenuBarLabel(bridge: env.bridge, health: env.health)
        }

        Settings {
            SettingsView()
                .environmentObject(env.settings)
                .environmentObject(env.store)
                .environmentObject(env.bridge)
                .environmentObject(env.health)
                .environmentObject(env.network)
                .environmentObject(env.loginItem)
                .environmentObject(env.keystone)
        }

        Window("Camera Bridge Protokoll", id: "logs") {
            LogView()
                .environmentObject(env.log)
        }
        .windowResizability(.contentMinSize)
    }
}

/// Monochromes Menüleisten-Symbol, das den Zustand zeigt.
struct MenuBarLabel: View {
    @ObservedObject var bridge: BridgeController
    @ObservedObject var health: HealthMonitor

    var body: some View {
        Image(systemName: symbolName).accessibilityLabel("Camera Bridge")
    }

    private var symbolName: String {
        switch bridge.status {
        case .running: return health.health.values.allSatisfy(\.ok) ? "video.fill" : "video.badge.ellipsis"
        case .starting, .stopping: return "video"
        case .stopped: return "video.slash"
        case .crashed: return "exclamationmark.triangle.fill"
        }
    }
}
