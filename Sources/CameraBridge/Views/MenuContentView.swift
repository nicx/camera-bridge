import SwiftUI
import AppKit

/// Das Menü hinter dem Menüleisten-Symbol.
struct MenuContentView: View {
    @EnvironmentObject var store: CameraStore
    @EnvironmentObject var bridge: BridgeController
    @EnvironmentObject var health: HealthMonitor
    @EnvironmentObject var network: NetworkHelper
    @EnvironmentObject var loginItem: LoginItemManager
    @EnvironmentObject var keystone: KeystoneController
    @EnvironmentObject var settings: AppSettings
    @Environment(\.openWindow) private var openWindow
    @Environment(\.openSettings) private var openSettings

    var body: some View {
        Text(statusLine)

        Divider()

        Button("Starten") { bridge.start() }.disabled(bridge.status.isActive || bridge.status == .stopping)
        Button("Stoppen") { bridge.stop() }.disabled(!bridge.status.isActive)
        Button("Neu starten") { bridge.restart() }.disabled(bridge.status == .stopping)

        if settings.keystoneEnabled {
            Text(keystone.summary).font(.caption)
        }

        Divider()

        Text("Kameras (Klick kopiert die Adresse für Protect)").font(.caption)
        ForEach(store.cameras) { cam in
            Button("\(mark(for: cam))  \(cam.name)  ·  \(cam.adoptionAddress)") {
                NSPasteboard.general.clearContents()
                NSPasteboard.general.setString(cam.adoptionAddress, forType: .string)
            }
            .disabled(!cam.enabled)
        }

        let missing = network.missing(for: store.aliasIPs)
        if !missing.isEmpty {
            Divider()
            Text("\(missing.count) Adresse(n) fehlen auf dem Mac").font(.caption)
            Button("Netzwerk-Adressen einrichten…") {
                network.install(ips: store.aliasIPs)
                bridge.start()
            }
        }

        Divider()

        Button("Protokoll anzeigen…") { openWindow(id: "logs"); NSApp.activate(ignoringOtherApps: true) }

        Toggle("Beim Anmelden starten", isOn: Binding(
            get: { loginItem.isEnabled },
            set: { loginItem.setEnabled($0) }
        ))

        // Kein `SettingsLink`: als LSUIElement-App wird man durch das Öffnen nicht aktiviert,
        // das Fenster erschiene hinter anderen. Erst aktivieren, dann öffnen.
        Button("Einstellungen…") {
            NSApp.activate(ignoringOtherApps: true)
            openSettings()
        }

        Divider()

        Button("Camera Bridge beenden") { NSApplication.shared.terminate(nil) }
            .keyboardShortcut("q")
    }

    private func mark(for cam: Camera) -> String {
        guard bridge.status == .running, let h = health.health[cam.id] else { return "○" }
        if h.ok { return "●" }
        return h.onvifUp ? "◐" : "✕"
    }

    private var statusLine: String {
        switch bridge.status {
        case .stopped: return "Bridge gestoppt"
        case .starting: return "Bridge startet…"
        case .stopping: return "Bridge stoppt…"
        case .crashed(let r): return "Bridge-Fehler: \(r)"
        case .running:
            let up = bridge.uptimeDescription.map { " · seit \($0)" } ?? ""
            let ok = store.enabledCameras.filter { health.health[$0.id]?.ok == true }.count
            return "Bridge läuft · \(ok)/\(store.enabledCameras.count) Kameras ok\(up)"
        }
    }
}
