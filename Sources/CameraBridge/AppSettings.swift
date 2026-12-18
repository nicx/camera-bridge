import Foundation

/// Einstellungen in UserDefaults.
@MainActor
final class AppSettings: ObservableObject {
    static let shared = AppSettings()

    @Published var debugLogging: Bool {
        didSet { UserDefaults.standard.set(debugLogging, forKey: "debugLogging") }
    }
    /// Server beim Start der App automatisch starten.
    @Published var autoStart: Bool {
        didSet { UserDefaults.standard.set(autoStart, forKey: "autoStart") }
    }

    /// Keystone (KI-Erkennung über einen virtuellen UniFi AI Port) verwenden.
    @Published var keystoneEnabled: Bool {
        didSet { UserDefaults.standard.set(keystoneEnabled, forKey: "keystoneEnabled") }
    }
    /// Adresse der UniFi-Konsole (Protect), mit der sich Keystone verbindet.
    @Published var keystoneController: String {
        didSet { UserDefaults.standard.set(keystoneController, forKey: "keystoneController") }
    }
    /// Eigene Adresse des AI Ports (Alias-IP des Macs, Port 443).
    @Published var keystoneIP: String {
        didSet { UserDefaults.standard.set(keystoneIP, forKey: "keystoneIP") }
    }

    private init() {
        let d = UserDefaults.standard
        d.register(defaults: ["autoStart": true, "debugLogging": false, "keystoneEnabled": false,
                              "keystoneController": "192.168.1.1", "keystoneIP": "192.168.1.250"])
        debugLogging = d.bool(forKey: "debugLogging")
        autoStart = d.bool(forKey: "autoStart")
        keystoneEnabled = d.bool(forKey: "keystoneEnabled")
        keystoneController = d.string(forKey: "keystoneController") ?? "192.168.1.1"
        keystoneIP = d.string(forKey: "keystoneIP") ?? "192.168.1.250"
    }
}
