import Foundation

/// Erzeugt die YAML-Konfiguration für den gebündelten onvif-server aus der Kameraliste.
enum ConfigWriter {
    static func yaml(for cameras: [Camera]) -> String {
        var out = "onvif:\n"
        for c in cameras {
            out += """
              - mac: \(c.mac)
                hostname: \(c.bridgeIP)
                ports:
                  server: \(c.onvifPort)
                  rtsp: \(c.rtspPort)
                name: \(safe(c.name))
                uuid: \(c.uuid)
                highQuality:
            \(profile(c.high, quality: 4))
                lowQuality:
            \(profile(c.low, quality: 1))
                target:
                  hostname: \(c.targetHost)
                  ports:
                    rtsp: \(c.targetRtspPort)

            """
        }
        return out
    }

    private static func profile(_ p: StreamProfile, quality: Int) -> String {
        """
              rtsp: \(p.path)
              width: \(p.width)
              height: \(p.height)
              framerate: \(p.framerate)
              bitrate: \(p.bitrate)
              quality: \(quality)
        """
    }

    /// onvif-server ersetzt nur das erste Leerzeichen im Namen – daher gar keine zulassen.
    private static func safe(_ name: String) -> String {
        name.replacingOccurrences(of: " ", with: "-")
    }

    /// Prüft die Liste auf Fehler, die sonst erst im Betrieb auffallen.
    static func validate(_ cameras: [Camera]) -> [String] {
        var problems: [String] = []
        let on = cameras.filter(\.enabled)
        func dupes<T: Hashable>(_ key: (Camera) -> T, _ label: String) {
            var seen = Set<T>()
            for c in on where !seen.insert(key(c)).inserted { problems.append("\(label) doppelt: \(c.name)") }
        }
        dupes({ $0.bridgeIP + ":" + String($0.onvifPort) }, "ONVIF-Adresse")
        dupes({ $0.rtspPort }, "RTSP-Port")
        dupes({ $0.mac.lowercased() }, "MAC")
        dupes({ $0.uuid }, "UUID")
        dupes({ $0.bridgeIP }, "Bridge-IP (Protect hält gleiche IPs für dieselbe Kamera)")
        return problems
    }
}
