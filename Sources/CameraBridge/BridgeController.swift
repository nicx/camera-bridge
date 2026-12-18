import Foundation

/// Startet und überwacht den gebündelten onvif-server (Node-Kindprozess):
/// Start/Stopp/Neustart, Absturzerkennung mit Backoff-Neustart, Log-Erfassung.
@MainActor
final class BridgeController: ObservableObject {

    enum Status: Equatable {
        case stopped
        case starting
        case running
        case stopping
        case crashed(String)

        var isActive: Bool {
            switch self {
            case .starting, .running: return true
            default: return false
            }
        }
    }

    enum StartError: LocalizedError {
        case runtimeMissing
        case configInvalid([String])
        case addressesMissing([String])

        var errorDescription: String? {
            switch self {
            case .runtimeMissing:
                return "Laufzeit fehlt (Node/onvif-server). Das .app-Bundle wurde ohne Scripts/bundle-runtime.sh gebaut."
            case .configInvalid(let p):
                return "Konfiguration ungültig: " + p.joined(separator: "; ")
            case .addressesMissing(let ips):
                return "Adressen fehlen auf dem Mac: " + ips.joined(separator: ", ") + " – im Menü „Netzwerk-Adressen einrichten“."
            }
        }
    }

    @Published private(set) var status: Status = .stopped
    @Published private(set) var startedAt: Date?

    private let store: CameraStore
    private let log: LogStore
    private let settings: AppSettings
    private let network: NetworkHelper

    private var process: Process?
    private var intentionalStop = false
    private var startAfterStop = false
    private var restartAttempt = 0
    private var pendingRestart: DispatchWorkItem?
    private let backoff: [Double] = [2, 5, 10, 30, 60]

    init(store: CameraStore, log: LogStore, settings: AppSettings, network: NetworkHelper) {
        self.store = store
        self.log = log
        self.settings = settings
        self.network = network
    }

    var uptimeDescription: String? {
        guard let startedAt, status == .running else { return nil }
        let s = Int(Date().timeIntervalSince(startedAt))
        if s < 60 { return "\(s) s" }
        if s < 3600 { return "\(s / 60) min" }
        return "\(s / 3600) h \((s % 3600) / 60) min"
    }

    // MARK: - Steuerung

    func start() {
        guard process == nil else { return }
        pendingRestart?.cancel()
        pendingRestart = nil
        intentionalStop = false
        do {
            try launch()
        } catch {
            status = .crashed(error.localizedDescription)
            log.appendSystem("Start fehlgeschlagen: \(error.localizedDescription)")
            scheduleRestart()
        }
    }

    func stop() {
        pendingRestart?.cancel()
        pendingRestart = nil
        startAfterStop = false
        intentionalStop = true
        if let process, process.isRunning {
            status = .stopping
            process.terminate()
        } else {
            status = .stopped
            startedAt = nil
        }
    }

    func restart() {
        if let process, process.isRunning {
            startAfterStop = true
            intentionalStop = true
            status = .stopping
            process.terminate()
        } else {
            start()
        }
    }

    /// App wird beendet: Kindprozess sofort beenden.
    func terminateNow() {
        pendingRestart?.cancel()
        intentionalStop = true
        if let process, process.isRunning {
            process.terminate()
            let deadline = Date().addingTimeInterval(2)
            while process.isRunning && Date() < deadline { usleep(50_000) }
        }
    }

    // MARK: - Intern

    private func launch() throws {
        let fm = FileManager.default
        guard fm.isExecutableFile(atPath: Paths.nodeBinary.path), fm.fileExists(atPath: Paths.serverMain.path) else {
            throw StartError.runtimeMissing
        }
        store.reload()
        if let e = store.loadError { throw StartError.configInvalid([e]) }
        let problems = ConfigWriter.validate(store.cameras)
        guard problems.isEmpty else { throw StartError.configInvalid(problems) }
        guard !store.enabledCameras.isEmpty else { throw StartError.configInvalid(["keine Kamera aktiviert"]) }

        network.refresh()
        let missing = network.missing(for: store.aliasIPs)
        guard missing.isEmpty else { throw StartError.addressesMissing(missing) }

        try ConfigWriter.yaml(for: store.enabledCameras).write(to: Paths.generatedConfig, atomically: true, encoding: .utf8)

        let proc = Process()
        proc.executableURL = Paths.nodeBinary
        proc.currentDirectoryURL = Paths.serverDir
        var args = ["main.js", Paths.generatedConfig.path]
        if settings.debugLogging { args.append("--debug") }
        proc.arguments = args
        proc.environment = ["HOME": NSHomeDirectory(), "PATH": "/usr/bin:/bin"]

        let out = Pipe()
        let err = Pipe()
        proc.standardOutput = out
        proc.standardError = err
        for pipe in [out, err] {
            pipe.fileHandleForReading.readabilityHandler = { [weak self] h in
                let data = h.availableData
                guard !data.isEmpty, let s = String(data: data, encoding: .utf8) else { return }
                Task { @MainActor in self?.log.append(s) }
            }
        }
        proc.terminationHandler = { [weak self] p in
            out.fileHandleForReading.readabilityHandler = nil
            err.fileHandleForReading.readabilityHandler = nil
            let code = p.terminationStatus
            Task { @MainActor in self?.handleTermination(code: code, process: p) }
        }

        status = .starting
        try proc.run()
        process = proc
        startedAt = Date()
        log.appendSystem("onvif-server gestartet (PID \(proc.processIdentifier), \(store.enabledCameras.count) Kameras)")

        // Nach 3 s ohne Absturz gilt der Start als erfolgreich.
        DispatchQueue.main.asyncAfter(deadline: .now() + 3) { [weak self] in
            guard let self, self.process === proc, proc.isRunning, self.status == .starting else { return }
            self.status = .running
            self.restartAttempt = 0
        }
    }

    private func handleTermination(code: Int32, process p: Process) {
        guard process === p else { return }
        process = nil
        startedAt = nil
        if intentionalStop {
            status = .stopped
            log.appendSystem("onvif-server gestoppt")
            if startAfterStop {
                startAfterStop = false
                start()
            }
            return
        }
        status = .crashed("Beendet mit Code \(code)")
        log.appendSystem("onvif-server unerwartet beendet (Code \(code))")
        scheduleRestart()
    }

    private func scheduleRestart() {
        let delay = backoff[min(restartAttempt, backoff.count - 1)]
        restartAttempt += 1
        log.appendSystem("Neustart in \(Int(delay)) s (Versuch \(restartAttempt))")
        let work = DispatchWorkItem { [weak self] in
            Task { @MainActor in self?.start() }
        }
        pendingRestart = work
        DispatchQueue.main.asyncAfter(deadline: .now() + delay, execute: work)
    }
}
