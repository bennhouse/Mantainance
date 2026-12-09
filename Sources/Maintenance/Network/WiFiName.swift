// SPDX-License-Identifier: GPL-3.0-or-later
import AppKit
import CoreLocation
import CoreWLAN
import Foundation

/// The name of the Wi-Fi network. macOS treats it as location data: without the Location
/// permission every app (and `ipconfig`, `system_profiler`) only gets "<redacted>".
@MainActor
final class WiFiName: NSObject, ObservableObject, CLLocationManagerDelegate {
    static let shared = WiFiName()
    private let manager = CLLocationManager()
    @Published private(set) var status: CLAuthorizationStatus

    override init() {
        status = manager.authorizationStatus
        super.init()
        manager.delegate = self
    }

    var state: Permissions.State {
        switch status {
        case .authorizedAlways: return .granted
        case .denied, .restricted: return .denied
        case .notDetermined: return .notAsked
        @unknown default: return .granted
        }
    }

    /// Shows macOS's Location request (only the first time; later it must be turned on in Settings).
    func request() {
        if status == .notDetermined { manager.requestWhenInUseAuthorization() }
        else if status == .denied { Self.openSettings() }
    }

    static func openSettings() {
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_LocationServices") {
            NSWorkspace.shared.open(url)
        }
    }

    nonisolated func locationManagerDidChangeAuthorization(_ m: CLLocationManager) {
        let s = m.authorizationStatus
        Task { @MainActor in
            self.status = s
            LiveStats.shared.refreshInterfaces()
        }
    }

    /// Wi-Fi interfaces (BSD names) and the network each is joined to (nil: not readable or not joined).
    nonisolated static func networks() -> [String: String?] {
        let client = CWWiFiClient.shared()
        var out: [String: String?] = [:]
        for name in client.interfaceNames() ?? [] {
            out[name] = client.interface(withName: name)?.ssid()
        }
        return out
    }
}
