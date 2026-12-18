import Foundation
import Darwin

/// Prüft regelmäßig je Kamera: Antwortet die virtuelle ONVIF-Adresse (Bridge läuft, Alias da)?
/// Ist die echte Kamera per RTSP-Port erreichbar?
@MainActor
final class HealthMonitor: ObservableObject {
    struct Health: Equatable {
        var onvifUp: Bool
        var targetUp: Bool
        var ok: Bool { onvifUp && targetUp }
    }

    @Published private(set) var health: [String: Health] = [:]
    private var timer: Timer?
    private weak var store: CameraStore?

    func start(store: CameraStore) {
        self.store = store
        timer?.invalidate()
        timer = Timer.scheduledTimer(withTimeInterval: 10, repeats: true) { [weak self] _ in
            Task { @MainActor in await self?.refresh() }
        }
        Task { await refresh() }
    }

    func refresh() async {
        guard let store else { return }
        let cams = store.enabledCameras
        let result = await Self.probeAll(cams)
        health = result
    }

    private nonisolated static func probeAll(_ cams: [Camera]) async -> [String: Health] {
        await withTaskGroup(of: (String, Health).self) { group in
            for c in cams {
                group.addTask {
                    let onvif = tcpProbe(host: c.bridgeIP, port: c.onvifPort, timeout: 1.5)
                    let target = tcpProbe(host: c.targetHost, port: c.targetRtspPort, timeout: 1.5)
                    return (c.id, Health(onvifUp: onvif, targetUp: target))
                }
            }
            var out: [String: Health] = [:]
            for await (id, h) in group { out[id] = h }
            return out
        }
    }
}

/// Blockierender TCP-Verbindungstest mit Timeout (läuft in einer Hintergrund-Task).
nonisolated func tcpProbe(host: String, port: Int, timeout: TimeInterval) -> Bool {
    var hints = addrinfo()
    hints.ai_family = AF_INET
    hints.ai_socktype = SOCK_STREAM
    var res: UnsafeMutablePointer<addrinfo>?
    guard getaddrinfo(host, String(port), &hints, &res) == 0, let ai = res else { return false }
    defer { freeaddrinfo(res) }
    let fd = socket(ai.pointee.ai_family, ai.pointee.ai_socktype, ai.pointee.ai_protocol)
    guard fd >= 0 else { return false }
    defer { close(fd) }
    _ = fcntl(fd, F_SETFL, fcntl(fd, F_GETFL) | O_NONBLOCK)
    if connect(fd, ai.pointee.ai_addr, ai.pointee.ai_addrlen) == 0 { return true }
    guard errno == EINPROGRESS else { return false }
    var pfd = pollfd(fd: fd, events: Int16(POLLOUT), revents: 0)
    guard poll(&pfd, 1, Int32(timeout * 1000)) > 0 else { return false }
    var err: Int32 = 0
    var len = socklen_t(MemoryLayout<Int32>.size)
    getsockopt(fd, SOL_SOCKET, SO_ERROR, &err, &len)
    return err == 0
}
