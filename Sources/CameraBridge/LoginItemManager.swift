import Foundation
import ServiceManagement

/// „Beim Anmelden starten“ über `SMAppService.mainApp` (nur aus einem gebauten .app-Bundle).
@MainActor
final class LoginItemManager: ObservableObject {
    @Published private(set) var isEnabled = false
    @Published private(set) var lastError: String?

    init() { refresh() }

    func refresh() { isEnabled = SMAppService.mainApp.status == .enabled }

    func setEnabled(_ enabled: Bool) {
        lastError = nil
        do {
            if enabled {
                if SMAppService.mainApp.status != .enabled { try SMAppService.mainApp.register() }
            } else {
                try SMAppService.mainApp.unregister()
            }
        } catch {
            lastError = error.localizedDescription
        }
        refresh()
    }
}
