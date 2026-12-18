import Foundation

/// Ein Videostream einer Kamera (Hauptstream = hohe, Substream = niedrige Qualität in Protect).
struct StreamProfile: Codable, Equatable {
    var path: String          // RTSP-Pfad auf der Kamera, z. B. "/ch1"
    var width: Int
    var height: Int
    var bitrate: Int          // kbit/s (nur Metadaten für Protect)
    var framerate: Int = 20
}

/// Eine virtuelle ONVIF-Kamera. Protect unterscheidet Kameras nach ihrer IP-Adresse:
/// jede Kamera braucht deshalb eine **eigene** `bridgeIP` auf dem Mac.
struct Camera: Codable, Identifiable, Equatable {
    var id: String
    var name: String              // ohne Leerzeichen (wird zur ONVIF-Seriennummer)
    var enabled: Bool = true
    var targetHost: String        // echte Kamera
    var targetRtspPort: Int = 8554
    var bridgeIP: String          // Adresse, die Protect aufnimmt
    var onvifPort: Int            // ONVIF-Port der virtuellen Kamera
    var rtspPort: Int             // lokaler RTSP-Durchleitungsport (pro Kamera eindeutig)
    var mac: String               // virtuelle MAC (nur ONVIF-Metadaten)
    var uuid: String
    var high: StreamProfile
    var low: StreamProfile

    /// Eingabe in Protect → „Advanced Adoption“ (der Port ist dort nötig).
    var adoptionAddress: String { "\(bridgeIP):\(onvifPort)" }
}

enum DefaultCameras {
    /// Beispiel für den ersten Start: eine Kamera mit Platzhalter-Adressen. Zieladresse, Bridge-Adresse und Namen
    /// in `~/Library/CameraBridge/cameras.json` anpassen (je Kamera eine eigene `bridgeIP`, eigene Ports).
    static func make() -> [Camera] {
        [
            Camera(id: "kamera-1", name: "Kamera-1",
                   targetHost: "192.168.1.50", bridgeIP: "192.168.1.201", onvifPort: 8095, rtspPort: 8554,
                   mac: "a2:a2:a2:a2:a2:a1", uuid: UUID().uuidString.lowercased(),
                   high: StreamProfile(path: "/ch1", width: 1920, height: 1080, bitrate: 1024),
                   low: StreamProfile(path: "/ch2", width: 1280, height: 720, bitrate: 768)),
        ]
    }
}

/// Lädt/speichert die Kameraliste als JSON unter `~/Library/CameraBridge/cameras.json`.
@MainActor
final class CameraStore: ObservableObject {
    @Published private(set) var cameras: [Camera] = []
    @Published private(set) var loadError: String?

    init() { reload() }

    /// Alle Adressen, die als Alias auf dem Mac liegen müssen: Kamera-Adressen (+ AI-Port-Adresse mit Keystone).
    @MainActor var aliasIPs: [String] {
        var ips = enabledCameras.map(\.bridgeIP)
        let settings = AppSettings.shared
        if settings.keystoneEnabled, !ips.contains(settings.keystoneIP) { ips.append(settings.keystoneIP) }
        return ips
    }

    func reload() {
        loadError = nil
        let fm = FileManager.default
        try? fm.createDirectory(at: Paths.dataDir, withIntermediateDirectories: true)
        if !fm.fileExists(atPath: Paths.camerasFile.path) {
            cameras = DefaultCameras.make()
            save()
            return
        }
        do {
            let data = try Data(contentsOf: Paths.camerasFile)
            cameras = try JSONDecoder().decode([Camera].self, from: data)
        } catch {
            loadError = "cameras.json nicht lesbar: \(error.localizedDescription)"
        }
    }

    func save() {
        let enc = JSONEncoder()
        enc.outputFormatting = [.prettyPrinted, .sortedKeys]
        if let data = try? enc.encode(cameras) { try? data.write(to: Paths.camerasFile, options: .atomic) }
    }

    var enabledCameras: [Camera] { cameras.filter(\.enabled) }
}
