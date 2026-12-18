import AppKit
import Darwin

/// Die virtuellen Kameras brauchen je eine eigene IP auf dem Mac (Protect unterscheidet nach IP).
/// Zusätzliche Adressen („Aliase“) auf einer Schnittstelle zu setzen verlangt root. Das passiert
/// über einen kleinen Boot-LaunchDaemon, den die App – wie bei ntp-server – mit einem einmaligen
/// Admin-Prompt installiert (kein Terminal, kein sudo nötig).
@MainActor
final class NetworkHelper: ObservableObject {
    @Published private(set) var assigned: Set<String> = []
    @Published private(set) var daemonInstalled = false
    @Published private(set) var installedIPs: [String] = []
    @Published var lastError: String?

    init() { refresh() }

    func refresh() {
        assigned = NetworkHelper.localIPv4Addresses()
        daemonInstalled = FileManager.default.fileExists(atPath: Paths.aliasDaemonPlist)
        installedIPs = NetworkHelper.readInstalledIPs()
    }

    /// Alle IPv4-Adressen, die der Mac gerade trägt.
    nonisolated static func localIPv4Addresses() -> Set<String> {
        var result = Set<String>()
        var ifaddr: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&ifaddr) == 0, let first = ifaddr else { return result }
        defer { freeifaddrs(ifaddr) }
        var ptr: UnsafeMutablePointer<ifaddrs>? = first
        while let p = ptr {
            if let sa = p.pointee.ifa_addr, sa.pointee.sa_family == UInt8(AF_INET) {
                var host = [CChar](repeating: 0, count: Int(NI_MAXHOST))
                if getnameinfo(sa, socklen_t(sa.pointee.sa_len), &host, socklen_t(host.count), nil, 0, NI_NUMERICHOST) == 0 {
                    result.insert(String(cString: host))
                }
            }
            ptr = p.pointee.ifa_next
        }
        return result
    }

    func missing(for ips: [String]) -> [String] { ips.filter { !assigned.contains($0) } }

    /// IP-Liste aus dem installierten Skript (Zeile `IPS="…"`).
    private static func readInstalledIPs() -> [String] {
        guard let text = try? String(contentsOfFile: Paths.aliasScript, encoding: .utf8) else { return [] }
        for line in text.split(separator: "\n") where line.hasPrefix("IPS=\"") {
            let inner = line.dropFirst(5).dropLast()
            return inner.split(separator: " ").map(String.init)
        }
        return []
    }

    // MARK: - Installation (root per Admin-Prompt)

    private static func script(ips: [String]) -> String {
        """
        #!/bin/sh
        # Verwaltet von CameraBridge: legt die virtuellen Kamera-Adressen als Alias auf der
        # Schnittstelle an, die im selben /24-Netz liegt. Idempotent; läuft beim Start und jede Minute.
        IPS="\(ips.joined(separator: " "))"
        for ip in $IPS; do
          prefix=${ip%.*}
          iface=$(/sbin/ifconfig | /usr/bin/awk -v p="$prefix." '/^[a-z0-9]+:/{i=substr($1,1,length($1)-1)} $1=="inet" && index($2,p)==1 && $4=="0xffffff00"{print i; exit}')
          [ -n "$iface" ] || continue
          /sbin/ifconfig "$iface" | /usr/bin/grep -q "inet $ip " || /sbin/ifconfig "$iface" alias "$ip" 255.255.255.255
          # Der Mac erreicht seine eigenen Alias-Adressen sonst nicht ("Host is down", Route REJECT):
          # Zugriffe auf diese Adressen (z. B. Keystone -> Bridge) gehen über Loopback.
          /sbin/route -n get "$ip" 2>/dev/null | /usr/bin/grep -q "interface: lo0" || {
            /sbin/route -n delete -host "$ip" >/dev/null 2>&1
            /sbin/route -n add -host "$ip" 127.0.0.1 >/dev/null 2>&1
          }
        done
        """
    }

    private static func plist() -> String {
        """
        <?xml version="1.0" encoding="UTF-8"?>
        <!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
        <plist version="1.0">
        <dict>
            <key>Label</key><string>\(Paths.aliasDaemonLabel)</string>
            <key>ProgramArguments</key>
            <array><string>/bin/sh</string><string>\(Paths.aliasScript)</string></array>
            <key>RunAtLoad</key><true/>
            <key>StartInterval</key><integer>60</integer>
        </dict>
        </plist>
        """
    }

    @discardableResult
    func install(ips: [String]) -> Bool {
        lastError = nil
        let tmp = NSTemporaryDirectory()
        let tmpScript = tmp + "camerabridge-aliases.sh"
        let tmpPlist = tmp + "\(Paths.aliasDaemonLabel).plist"
        let tmpInstall = tmp + "camerabridge-install.sh"
        let install = """
        #!/bin/sh
        set -e
        mkdir -p /usr/local/libexec
        cp '\(tmpScript)' '\(Paths.aliasScript)'
        chown root:wheel '\(Paths.aliasScript)'
        chmod 755 '\(Paths.aliasScript)'
        cp '\(tmpPlist)' '\(Paths.aliasDaemonPlist)'
        chown root:wheel '\(Paths.aliasDaemonPlist)'
        chmod 644 '\(Paths.aliasDaemonPlist)'
        launchctl bootout system '\(Paths.aliasDaemonPlist)' 2>/dev/null || true
        launchctl bootstrap system '\(Paths.aliasDaemonPlist)'
        launchctl enable system/\(Paths.aliasDaemonLabel)
        /bin/sh '\(Paths.aliasScript)'
        """
        do {
            try Self.script(ips: ips).write(toFile: tmpScript, atomically: true, encoding: .utf8)
            try Self.plist().write(toFile: tmpPlist, atomically: true, encoding: .utf8)
            try install.write(toFile: tmpInstall, atomically: true, encoding: .utf8)
        } catch {
            lastError = "Vorbereitung fehlgeschlagen: \(error.localizedDescription)"
            return false
        }
        let ok = runPrivileged(path: tmpInstall)
        refresh()
        return ok
    }

    @discardableResult
    func uninstall() -> Bool {
        lastError = nil
        let tmpScript = NSTemporaryDirectory() + "camerabridge-uninstall.sh"
        let aliasLines = installedIPs.map { ip -> String in
            let prefix = ip.split(separator: ".").dropLast().joined(separator: ".")
            return "iface=$(/sbin/ifconfig | /usr/bin/awk -v p=\"\(prefix).\" '/^[a-z0-9]+:/{i=substr($1,1,length($1)-1)} $1==\"inet\" && index($2,p)==1{print i; exit}'); [ -n \"$iface\" ] && /sbin/ifconfig \"$iface\" -alias \(ip) 2>/dev/null; /sbin/route -n delete -host \(ip) >/dev/null 2>&1 || true"
        }.joined(separator: "\n")
        let body = """
        #!/bin/sh
        launchctl bootout system '\(Paths.aliasDaemonPlist)' 2>/dev/null || true
        rm -f '\(Paths.aliasDaemonPlist)' '\(Paths.aliasScript)'
        \(aliasLines)
        """
        do { try body.write(toFile: tmpScript, atomically: true, encoding: .utf8) }
        catch { lastError = "Vorbereitung fehlgeschlagen: \(error.localizedDescription)"; return false }
        let ok = runPrivileged(path: tmpScript)
        refresh()
        return ok
    }

    /// Führt ein Shell-Skript als root aus (einmaliger Admin-Prompt). false bei Fehler/Abbruch.
    private func runPrivileged(path: String) -> Bool {
        let src = "do shell script \"/bin/sh -- '\(path)'\" with administrator privileges"
        guard let apple = NSAppleScript(source: src) else {
            lastError = "AppleScript konnte nicht erstellt werden."; return false
        }
        var info: NSDictionary?
        apple.executeAndReturnError(&info)
        if let err = info {
            if (err["NSAppleScriptErrorNumber"] as? Int) == -128 { return false } // Abbruch durch den Nutzer
            lastError = (err["NSAppleScriptErrorMessage"] as? String) ?? "\(err)"
            return false
        }
        return true
    }
}
