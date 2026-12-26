import ServiceManagement

/// macOS itself is the record of whether the app opens at login; nothing is cached that could drift.
@MainActor
enum LoginItem {
    static var status: String {
        switch SMAppService.mainApp.status {
        case .enabled: "on"
        case .requiresApproval: "needs approval"
        default: "off"
        }
    }

    /// Returns a message when macOS refuses.
    static func toggle() -> String? {
        let service = SMAppService.mainApp
        do {
            switch service.status {
            case .enabled: try service.unregister()
            case .requiresApproval: SMAppService.openSystemSettingsLoginItems()
            default: try service.register()
            }
            return nil
        } catch {
            return "macOS refused: \(error.localizedDescription)"
        }
    }
}
