import SwiftUI
import AppKit

struct SettingsView: View {
    @EnvironmentObject var settings: AppSettings
    @EnvironmentObject var store: CameraStore
    @EnvironmentObject var bridge: BridgeController
    @EnvironmentObject var health: HealthMonitor
    @EnvironmentObject var network: NetworkHelper
    @EnvironmentObject var loginItem: LoginItemManager
    @EnvironmentObject var keystone: KeystoneController

    var body: some View {
        Form {
            Section("Kameras") {
                if let err = store.loadError { Text(err).foregroundStyle(.red) }
                ForEach(store.cameras) { cam in
                    HStack(alignment: .firstTextBaseline) {
                        Text(statusMark(cam)).frame(width: 18)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(cam.name)
                            Text("Protect: \(cam.adoptionAddress)  ·  Kamera: \(cam.targetHost):\(cam.targetRtspPort)")
                                .font(.caption).foregroundStyle(.secondary)
                        }
                        Spacer()
                        Button("Adresse kopieren") {
                            NSPasteboard.general.clearContents()
                            NSPasteboard.general.setString(cam.adoptionAddress, forType: .string)
                        }
                    }
                }
                HStack {
                    Button("cameras.json im Finder zeigen") {
                        NSWorkspace.shared.activateFileViewerSelecting([Paths.camerasFile])
                    }
                    Button("Neu laden") { store.reload(); bridge.restart() }
                }
                Text("Die Kameraliste liegt in cameras.json. Nach Änderungen „Neu laden“. In Protect jede Kamera unter Advanced Adoption mit der angezeigten Adresse (IP:Port) und den RTSP-Zugangsdaten der echten Kamera aufnehmen.")
                    .font(.caption).foregroundStyle(.secondary)
            }

            Section("Netzwerk-Adressen (Alias-IPs)") {
                let ips = store.aliasIPs
                let missing = network.missing(for: ips)
                Text(missing.isEmpty ? "Alle \(ips.count) Adressen sind auf dem Mac vorhanden."
                                     : "\(missing.count) von \(ips.count) Adressen fehlen: \(missing.joined(separator: ", "))")
                Text(network.daemonInstalled ? "Boot-Dienst installiert (setzt die Adressen bei jedem Start)."
                                             : "Boot-Dienst nicht installiert – die Adressen gehen beim Neustart verloren.")
                    .font(.caption).foregroundStyle(.secondary)
                if network.daemonInstalled, Set(network.installedIPs) != Set(ips) {
                    Text("Die installierte Adressliste weicht von der Kameraliste ab – bitte aktualisieren.")
                        .font(.caption).foregroundStyle(.orange)
                }
                if let e = network.lastError { Text(e).font(.caption).foregroundStyle(.red) }
                HStack {
                    Button(network.daemonInstalled ? "Adressen aktualisieren…" : "Adressen einrichten…") {
                        if network.install(ips: ips) { bridge.restart() }
                    }
                    Button("Entfernen…") { network.uninstall() }.disabled(!network.daemonInstalled)
                    Button("Prüfen") { network.refresh() }
                }
                Text("Braucht einmalig Administrator-Rechte (Passwort-Abfrage). Das VLAN selbst legst du in den Systemeinstellungen → Netzwerk an.")
                    .font(.caption).foregroundStyle(.secondary)
            }

            Section("Keystone (KI-Erkennung in Protect)") {
                Toggle("Keystone verwenden", isOn: $settings.keystoneEnabled)
                if settings.keystoneEnabled {
                    TextField("UniFi-Konsole (Protect)", text: $settings.keystoneController)
                    TextField("Adresse des AI Ports", text: $settings.keystoneIP)
                    Text(keystone.summary)
                    if !keystone.runtimeAvailable {
                        Text("Die Keystone-Laufzeit fehlt im App-Paket.").font(.caption).foregroundStyle(.red)
                    } else if !keystone.ffmpegAvailable {
                        Text("ffmpeg fehlt im App-Paket.").font(.caption).foregroundStyle(.red)
                    }
                    if let e = keystone.lastError { Text(e).font(.caption).foregroundStyle(.red) }
                    HStack {
                        Button(keystone.installed ? "Keystone aktualisieren…" : "Keystone einrichten…") {
                            let ips = store.aliasIPs
                            if !network.missing(for: ips).isEmpty { _ = network.install(ips: ips) }
                            _ = keystone.install()
                        }
                        Button("Entfernen…") { _ = keystone.uninstall() }.disabled(!keystone.installed)
                    }
                    Text("Keystone spielt in Protect einen virtuellen AI Port. Danach den AI Port in Protect aufnehmen und in den Kameraeinstellungen den Smart Detections zuordnen. Braucht einmalig Administrator-Rechte (Port 443).")
                        .font(.caption).foregroundStyle(.secondary)
                }
            }

            Section("Betrieb") {
                Toggle("Beim Anmelden starten", isOn: Binding(get: { loginItem.isEnabled }, set: { loginItem.setEnabled($0) }))
                if let e = loginItem.lastError { Text(e).font(.caption).foregroundStyle(.red) }
                Toggle("Bridge beim Start der App starten", isOn: $settings.autoStart)
                Toggle("Ausführliches Protokoll (ONVIF-Anfragen)", isOn: $settings.debugLogging)
                    .help("Wirkt beim nächsten Start der Bridge.")
            }
        }
        .formStyle(.grouped)
        .frame(width: 620, height: 720)
        .onAppear { network.refresh() }
    }

    private func statusMark(_ cam: Camera) -> String {
        guard cam.enabled else { return "–" }
        guard bridge.status == .running, let h = health.health[cam.id] else { return "○" }
        if h.ok { return "●" }
        return h.onvifUp ? "◐" : "✕"
    }
}
