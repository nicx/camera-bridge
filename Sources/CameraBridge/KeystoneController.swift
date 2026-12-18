import Foundation

/// Keystone (virtueller UniFi AI Port): Konfiguration erzeugen, den Dienst als LaunchDaemon einrichten
/// und entfernen, Status von Keystones lokaler Status-Schnittstelle abfragen.
///
/// Warum ein LaunchDaemon: Protect nimmt den AI Port nur über TCP 443 auf, und diesen Port darf unter
/// macOS ohne root nur launchd öffnen (Socket-Aktivierung). Der Prozess selbst läuft als der angemeldete Nutzer.
@MainActor
final class KeystoneController: ObservableObject {

    struct Status: Equatable {
        var reachable = false       // Status-Schnittstelle antwortet (Keystone läuft)
        var adopted = false         // von Protect aufgenommen
        var connected = false       // Verbindung zu Protect steht
        var pairedCameras = 0       // Kameras, die dem AI Port zugeordnet sind
        var smartEvents = 0         // erkannte Ereignisse seit Start
        var lastError: String?
    }

    @Published private(set) var status = Status()
    @Published private(set) var installed = false
    @Published var lastError: String?

    private let log: LogStore
    private let settings: AppSettings
    private var timer: Timer?

    init(log: LogStore, settings: AppSettings) {
        self.log = log
        self.settings = settings
    }

    var runtimeAvailable: Bool {
        let fm = FileManager.default
        return fm.isExecutableFile(atPath: Paths.pythonBinary.path)
            && fm.fileExists(atPath: Paths.keystonePackages.appendingPathComponent("keystone").path)
    }
    var ffmpegAvailable: Bool { FileManager.default.isExecutableFile(atPath: Paths.ffmpegBinary.path) }

    func start() {
        refresh()
        timer?.invalidate()
        timer = Timer.scheduledTimer(withTimeInterval: 10, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.refresh() }
        }
    }

    // MARK: - Status

    func refresh() {
        installed = FileManager.default.fileExists(atPath: Paths.keystoneDaemonPlist)
        Task {
            let s = await Self.fetchStatus()
            if s != status { status = s }
        }
    }

    private nonisolated static func fetchStatus() async -> Status {
        var req = URLRequest(url: Paths.keystoneStatusURL)
        req.timeoutInterval = 3
        guard let (data, _) = try? await URLSession.shared.data(for: req),
              let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let ai = json["aiport"] as? [String: Any] else { return Status() }
        var s = Status(reachable: true)
        s.adopted = ai["adopted"] as? Bool ?? false
        s.connected = ai["connected"] as? Bool ?? false
        s.pairedCameras = (ai["pairedCameras"] as? [Any])?.count ?? 0
        s.smartEvents = ai["totalSmartEvents"] as? Int ?? 0
        s.lastError = ai["lastError"] as? String
        return s
    }

    var summary: String {
        guard settings.keystoneEnabled else { return "Keystone aus" }
        guard installed else { return "Keystone nicht eingerichtet" }
        guard status.reachable else { return "Keystone startet…" }
        guard status.adopted else { return "AI Port wartet auf Aufnahme in Protect" }
        guard status.connected else { return "AI Port: Verbindung zu Protect fehlt" }
        return "AI Port verbunden · \(status.pairedCameras) Kameras · \(status.smartEvents) Ereignisse"
    }

    // MARK: - Konfiguration

    private func configYAML() -> String {
        let ip = settings.keystoneIP
        return """
        # Von Camera Bridge erzeugt – Änderungen gehen beim nächsten Einrichten verloren.
        state_dir: \(Paths.keystoneState.path)
        log_level: \(settings.debugLogging ? "DEBUG" : "INFO")
        ffmpeg_path: \(Paths.ffmpegBinary.path)
        controller:
          host: \(settings.keystoneController)
        device:
          enabled: false          # nur AI Port: keine Datenbank nötig
          bind_host: \(ip)
          advertise_ip: \(ip)
        aiport:
          enabled: true
          hostname: camera-bridge-aiport
          bind_host: \(ip)
          advertise_ip: \(ip)
        web:
          enabled: true
          bind_host: 127.0.0.1
          port: 8088

        """
    }

    private func plist() -> String {
        let ip = settings.keystoneIP
        return """
        <?xml version="1.0" encoding="UTF-8"?>
        <!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
        <plist version="1.0"><dict>
          <key>Label</key><string>\(Paths.keystoneDaemonLabel)</string>
          <key>UserName</key><string>\(NSUserName())</string>
          <key>ProgramArguments</key><array>
            <string>\(Paths.pythonBinary.path)</string><string>-m</string><string>keystone.cli</string>
            <string>run</string><string>-c</string><string>\(Paths.keystoneConfig.path)</string>
          </array>
          <key>WorkingDirectory</key><string>\(Paths.keystoneDir.path)</string>
          <key>EnvironmentVariables</key><dict>
            <key>HOME</key><string>\(NSHomeDirectory())</string>
            <key>PATH</key><string>/usr/bin:/bin:/usr/sbin:/sbin</string>
            <key>PYTHONPATH</key><string>\(Paths.keystonePackages.path)</string>
            <key>PYTHONNOUSERSITE</key><string>1</string>
            <key>PYTHONDONTWRITEBYTECODE</key><string>1</string>
          </dict>
          <key>RunAtLoad</key><true/>
          <key>KeepAlive</key><true/>
          <key>Sockets</key><dict>
            <key>aiport-https</key><dict>
              <key>SockFamily</key><string>IPv4</string>
              <key>SockType</key><string>stream</string>
              <key>SockProtocol</key><string>TCP</string>
              <key>SockNodeName</key><string>\(ip)</string>
              <key>SockServiceName</key><string>443</string>
            </dict>
          </dict>
          <key>StandardOutPath</key><string>\(Paths.keystoneLog.path)</string>
          <key>StandardErrorPath</key><string>\(Paths.keystoneLog.path)</string>
        </dict></plist>
        """
    }

    // MARK: - Einrichten / Entfernen

    /// Schreibt Konfiguration + Plist und richtet den Dienst per Admin-Prompt ein.
    /// Setzt voraus, dass die Alias-Adresse des AI Ports bereits auf dem Mac liegt (NetworkHelper).
    func install() -> Bool {
        lastError = nil
        guard runtimeAvailable else { lastError = "Keystone-Laufzeit fehlt (Scripts/bundle-runtime.sh)."; return false }
        guard ffmpegAvailable else { lastError = "ffmpeg fehlt im App-Paket (Scripts/fetch-ffmpeg.sh)."; return false }
        let ip = settings.keystoneIP
        guard !ip.isEmpty, ip.split(separator: ".").count == 4 else { lastError = "AI-Port-Adresse ungültig."; return false }

        let fm = FileManager.default
        let tmp = NSTemporaryDirectory()
        let tmpPlist = tmp + "\(Paths.keystoneDaemonLabel).plist"
        let tmpScript = tmp + "camerabridge-keystone-install.sh"
        do {
            try fm.createDirectory(at: Paths.keystoneState, withIntermediateDirectories: true)
            try fm.createDirectory(at: Paths.logsDir, withIntermediateDirectories: true)
            try configYAML().write(to: Paths.keystoneConfig, atomically: true, encoding: .utf8)
            try plist().write(toFile: tmpPlist, atomically: true, encoding: .utf8)
        } catch { lastError = "Vorbereitung fehlgeschlagen: \(error.localizedDescription)"; return false }

        let net = ip.split(separator: ".").dropLast().joined(separator: ".") + ".0/24"
        let body = """
        #!/bin/sh
        set -e
        cp '\(tmpPlist)' '\(Paths.keystoneDaemonPlist)'
        chown root:wheel '\(Paths.keystoneDaemonPlist)'
        chmod 644 '\(Paths.keystoneDaemonPlist)'

        # ProxyManager leitet sonst jeden eingehenden Verkehr auf Port 80/443 zu Caddy um und
        # verdeckt damit den AI Port. Das Netz des AI Ports von der Umleitung ausnehmen.
        A='\(Paths.pfAnchorFile)'; X='\(Paths.pfExcludeFile)'
        if [ -f "$A" ]; then
          grep -qx '\(net)' "$X" 2>/dev/null || echo '\(net)' >> "$X"
          chown root:wheel "$X"; chmod 644 "$X"
          if ! grep -q 'no rdr inet proto tcp from any to \(net) ' "$A"; then
            { echo 'no rdr inet proto tcp from any to \(net) port { 80 443 }'; cat "$A"; } > "$A.new"
            mv "$A.new" "$A"; chown root:wheel "$A"; chmod 644 "$A"
          fi
          /sbin/pfctl -a com.proxymanager -f "$A" >/dev/null 2>&1 || true
        fi

        launchctl bootout system/\(Paths.keystoneDaemonLabel) 2>/dev/null || true
        for i in $(seq 1 30); do launchctl print system/\(Paths.keystoneDaemonLabel) >/dev/null 2>&1 || break; sleep 1; done
        launchctl bootstrap system '\(Paths.keystoneDaemonPlist)'
        launchctl enable system/\(Paths.keystoneDaemonLabel)
        """
        do { try body.write(toFile: tmpScript, atomically: true, encoding: .utf8) }
        catch { lastError = "Vorbereitung fehlgeschlagen: \(error.localizedDescription)"; return false }
        let ok = Privileged.run(path: tmpScript, error: &lastError)
        try? fm.removeItem(atPath: tmpScript)
        try? fm.removeItem(atPath: tmpPlist)
        log.appendSystem(ok ? "Keystone eingerichtet (AI Port \(ip):443)" : "Keystone einrichten fehlgeschlagen")
        refresh()
        return ok
    }

    func uninstall() -> Bool {
        lastError = nil
        let tmpScript = NSTemporaryDirectory() + "camerabridge-keystone-uninstall.sh"
        let body = """
        #!/bin/sh
        launchctl bootout system/\(Paths.keystoneDaemonLabel) 2>/dev/null || true
        rm -f '\(Paths.keystoneDaemonPlist)'
        """
        do { try body.write(toFile: tmpScript, atomically: true, encoding: .utf8) }
        catch { lastError = "Vorbereitung fehlgeschlagen: \(error.localizedDescription)"; return false }
        let ok = Privileged.run(path: tmpScript, error: &lastError)
        try? FileManager.default.removeItem(atPath: tmpScript)
        log.appendSystem(ok ? "Keystone-Dienst entfernt" : "Keystone entfernen fehlgeschlagen")
        refresh()
        return ok
    }
}

/// Führt ein Shell-Skript als root aus (einmaliger Admin-Prompt).
enum Privileged {
    @MainActor
    static func run(path: String, error: inout String?) -> Bool {
        let src = "do shell script \"/bin/sh -- '\(path)'\" with administrator privileges"
        guard let apple = NSAppleScript(source: src) else { error = "AppleScript konnte nicht erstellt werden."; return false }
        var info: NSDictionary?
        apple.executeAndReturnError(&info)
        if let err = info {
            if (err["NSAppleScriptErrorNumber"] as? Int) == -128 { return false }
            error = (err["NSAppleScriptErrorMessage"] as? String) ?? "\(err)"
            return false
        }
        return true
    }
}
