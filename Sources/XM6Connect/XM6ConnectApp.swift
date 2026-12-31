#if os(macOS)
import SwiftUI
import SonyProtocol

@main
struct XM6ConnectApp: App {
    @NSApplicationDelegateAdaptor private var delegate: AppDelegate
    @StateObject private var controller = AppDelegate.controller

    var body: some Scene {
        MenuBarExtra(isInserted: Binding(get: { controller.showsIcon }, set: { _ in })) {
            MenuContentView()
                .environmentObject(controller)
        } label: {
            MenuBarLabel(controller: controller)
        }
        .menuBarExtraStyle(.window)

        Settings {
            SettingsView()
                .environmentObject(controller)
        }
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    @MainActor static let controller = HeadphoneController()

    /// Opening the app again brings back the hidden icon, and with it Settings and Quit.
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows: Bool) -> Bool {
        Task { @MainActor in Self.controller.requestIcon() }
        return true
    }
}

/// The icon (and battery percentage) shown in the menu bar.
struct MenuBarLabel: View {
    @ObservedObject var controller: HeadphoneController

    var body: some View {
        let symbol: String = {
            switch controller.state.ambientSound?.mode {
            case .noiseCancelling?: return "headphones.circle.fill"
            case .ambientSound?: return "ear"
            default: return "headphones"
            }
        }()
        HStack(spacing: 3) {
            Image(systemName: symbol)
            if let battery = controller.state.battery {
                Text("\(battery.level)%")
            }
        }
    }
}

#else
// The app needs macOS (SwiftUI MenuBarExtra + IOBluetooth). This stub lets
// `swift build` / `swift test` succeed for the protocol library on Linux.
@main
struct XM6ConnectApp {
    static func main() {
        print("XM6 Connect only runs on macOS.")
    }
}
#endif
