import SwiftUI

struct MenuBarView: View {
    @ObservedObject var state: GuardState
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Image(systemName: iconName)
                    .foregroundStyle(iconColor)
                Text(headerText)
                    .font(.headline)
                Spacer()
            }

            HStack {
                Text(String(format: "Δg: %.4f", state.snapshot.deltaG))
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(.secondary)
                Spacer()
                if let lid = state.snapshot.lidAngle {
                    Text(String(format: "Lid: %.0f°", lid))
                        .font(.caption.monospacedDigit())
                        .foregroundStyle(.secondary)
                }
            }

            Divider()

            Button {
                state.toggleArm()
            } label: {
                Label(
                    actionLabel,
                    systemImage: state.mode == .disarmed ? "lock.shield" : "xmark.shield"
                )
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .buttonStyle(.borderedProminent)
            .tint(state.mode == .disarmed ? .accentColor : .red)

            Button {
                openWindow(id: "main")
                NSApp.activate(ignoringOtherApps: true)
            } label: {
                Label("Open TouchGuard", systemImage: "macwindow")
                    .frame(maxWidth: .infinity, alignment: .leading)
            }

            Divider()

            Button(role: .destructive) {
                state.shutdown()
                NSApp.terminate(nil)
            } label: {
                Label("Quit TouchGuard", systemImage: "power")
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .padding(12)
        .frame(width: 230)
    }

    private var iconName: String {
        switch state.mode {
        case .disarmed: return "shield.slash"
        case .arming: return "timer"
        case .armed: return "shield.checkered"
        case .triggered: return "exclamationmark.shield.fill"
        case .cooldown: return "arrow.clockwise.circle"
        }
    }

    private var iconColor: Color {
        switch state.mode {
        case .disarmed: return .secondary
        case .arming: return .orange
        case .armed: return .green
        case .triggered: return .red
        case .cooldown: return .yellow
        }
    }

    private var headerText: String {
        switch state.mode {
        case .disarmed: return "TouchGuard Disarmed"
        case .arming(let rem): return rem > 0 ? "Arming in \(rem)s..." : "Calibrating..."
        case .armed: return "Armed & Watching"
        case .triggered: return "Motion Detected!"
        case .cooldown(let rem): return "Re-arming in \(rem)s..."
        }
    }

    private var actionLabel: String {
        switch state.mode {
        case .disarmed: return "Arm Protection"
        case .arming: return "Cancel Arming"
        case .triggered: return "Stop Alarm"
        default: return "Disarm"
        }
    }
}
