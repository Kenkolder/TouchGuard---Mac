import SwiftUI
import AppKit

final class AppDelegate: NSObject, NSApplicationDelegate {
    var onTerminate: (() -> Void)?
    private var themeObserver: NSObjectProtocol?

    func applicationDidFinishLaunching(_ notification: Notification) {
        updateAdaptiveDockIcon()
        themeObserver = DistributedNotificationCenter.default().addObserver(
            forName: NSNotification.Name("AppleInterfaceThemeChangedNotification"),
            object: nil,
            queue: .main
        ) { [weak self] _ in
            self?.updateAdaptiveDockIcon()
        }
    }

    func applicationWillTerminate(_ notification: Notification) {
        if let themeObserver {
            DistributedNotificationCenter.default().removeObserver(themeObserver)
        }
        onTerminate?()
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        // Keep running in the menu bar if user closes the main window
        return false
    }

    /// Automatically swaps the Dock icon between monochrome Light and Dark variants when macOS switches appearance.
    private func updateAdaptiveDockIcon() {
        // When Assets.car is compiled via Xcode actool, let macOS handle Default/Dark/Clear/Tinted themes natively.
        guard Bundle.main.url(forResource: "Assets", withExtension: "car") == nil else { return }
        let style = UserDefaults.standard.string(forKey: "AppleInterfaceStyle")
        let isDark = (style?.lowercased() == "dark")
        let resourceName = isDark ? "AppIconDark" : "AppIconLight"
        if let url = Bundle.main.url(forResource: resourceName, withExtension: "png"),
           let image = NSImage(contentsOf: url) {
            NSApp.applicationIconImage = image
        }
    }
}

@main
struct TouchGuardApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    @StateObject private var state = GuardState()

    init() {
        // Allow headless CLI self-check without launching audio or UI
        if CommandLine.arguments.contains("--check-sensor") {
            let caps = MotionSensorManager.probeSensors()
            print("SENSOR_CHECK: accel=\(caps.hasAccelerometer) gyro=\(caps.hasGyroscope) lid=\(caps.hasLidAngleSensor) msg=\"\(caps.statusMessage)\"")
            if caps.hasAccelerometer {
                let manager = MotionSensorManager()
                var sampleCount = 0
                var lastSnap = MotionSnapshot()
                manager.onSnapshot = { snap in
                    sampleCount += 1
                    lastSnap = snap
                }
                manager.start()
                let deadline = Date().addingTimeInterval(0.75)
                while Date() < deadline {
                    RunLoop.current.run(mode: .default, before: Date().addingTimeInterval(0.05))
                }
                manager.stop()
                print(String(format: "LIVE_CHECK: updates=%d x=%.4fg y=%.4fg z=%.4fg lid=%@",
                             sampleCount,
                             lastSnap.accel.x, lastSnap.accel.y, lastSnap.accel.z,
                             lastSnap.lidAngle.map { String(format: "%.0fdeg", $0) } ?? "nil"))
                exit(sampleCount > 0 ? 0 : 2)
            }
            exit(1)
        }
    }

    var body: some Scene {
        Window("TouchGuard", id: "main") {
            ContentView(state: state)
                .onAppear {
                    appDelegate.onTerminate = {
                        Task { @MainActor in
                            state.shutdown()
                        }
                    }
                    NSApp.setActivationPolicy(.regular)
                    NSApp.activate(ignoringOtherApps: true)
                }
        }
        .windowResizability(.contentSize)
        .defaultSize(width: 560, height: 760)

        MenuBarExtra("TouchGuard", systemImage: menuBarSymbol) {
            MenuBarView(state: state)
        }
        .menuBarExtraStyle(.window)
    }

    private var menuBarSymbol: String {
        switch state.mode {
        case .disarmed: return "shield"
        case .arming: return "shield.lefthalf.filled"
        case .armed: return "shield.fill"
        case .triggered: return "exclamationmark.shield.fill"
        case .cooldown: return "shield.lefthalf.filled"
        }
    }
}
