import Foundation

/// Zentrale Pfade und Namen. Daten liegen bewusst unter `~/Library/CameraBridge`
/// (ohne Leerzeichen im Pfad, wie bei den anderen nicx-Apps).
enum Paths {
    static let bundleID = "app.camerabridge"
    static let aliasDaemonLabel = "app.camerabridge.aliases"
    static let aliasDaemonPlist = "/Library/LaunchDaemons/app.camerabridge.aliases.plist"
    static let aliasScript = "/usr/local/libexec/camerabridge-aliases.sh"
    static let keystoneDaemonLabel = "app.camerabridge.keystone"
    static let keystoneDaemonPlist = "/Library/LaunchDaemons/app.camerabridge.keystone.plist"
    static let pfAnchorFile = "/etc/pf.anchors/com.proxymanager"
    static let pfExcludeFile = "/etc/pf.anchors/com.proxymanager.exclude"

    static var library: URL {
        FileManager.default.urls(for: .libraryDirectory, in: .userDomainMask).first
            ?? URL(fileURLWithPath: NSHomeDirectory()).appendingPathComponent("Library")
    }

    static var dataDir: URL { library.appendingPathComponent("CameraBridge", isDirectory: true) }
    static var camerasFile: URL { dataDir.appendingPathComponent("cameras.json") }
    static var generatedConfig: URL { dataDir.appendingPathComponent("onvif-server.yaml") }
    static var logsDir: URL { library.appendingPathComponent("Logs/CameraBridge", isDirectory: true) }

    /// Gebündelte Laufzeit (siehe Scripts/bundle-runtime.sh).
    static var runtimeDir: URL {
        (Bundle.main.resourceURL ?? URL(fileURLWithPath: "/")).appendingPathComponent("Runtime", isDirectory: true)
    }
    static var nodeBinary: URL { runtimeDir.appendingPathComponent("node/bin/node") }
    static var serverDir: URL { runtimeDir.appendingPathComponent("onvif-server", isDirectory: true) }
    static var serverMain: URL { serverDir.appendingPathComponent("main.js") }

    // Keystone (virtueller UniFi AI Port)
    static var keystoneDir: URL { dataDir.appendingPathComponent("keystone", isDirectory: true) }
    static var keystoneConfig: URL { keystoneDir.appendingPathComponent("config.yaml") }
    static var keystoneState: URL { keystoneDir.appendingPathComponent("state", isDirectory: true) }
    static var keystoneLog: URL { logsDir.appendingPathComponent("keystone.log") }
    static var pythonBinary: URL { runtimeDir.appendingPathComponent("python/bin/python3") }
    static var keystonePackages: URL { runtimeDir.appendingPathComponent("keystone", isDirectory: true) }
    static var ffmpegBinary: URL { runtimeDir.appendingPathComponent("ffmpeg/ffmpeg") }
    static let keystoneStatusURL = URL(string: "http://127.0.0.1:8088/api/status")!
}
