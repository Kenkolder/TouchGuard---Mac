import SwiftUI

struct ContentView: View {
    @ObservedObject var state: GuardState

    private static let timeFormatter: DateFormatter = {
        let f = DateFormatter()
        f.dateFormat = "HH:mm:ss"
        return f
    }()

    var body: some View {
        ScrollView {
            VStack(spacing: 16) {
                heroCard
                liveMonitorCard
                controlsCard
                activityLogCard
            }
            .padding(20)
        }
        .frame(minWidth: 520, idealWidth: 560, minHeight: 720)
        .background(backgroundGradient)
    }

    private var backgroundGradient: some View {
        LinearGradient(
            colors: [
                Color(nsColor: .windowBackgroundColor),
                accentColor.opacity(0.06)
            ],
            startPoint: .topLeading,
            endPoint: .bottomTrailing
        )
        .ignoresSafeArea()
    }

    private var accentColor: Color {
        switch state.mode {
        case .disarmed: return .secondary
        case .arming: return .orange
        case .armed: return .green
        case .triggered: return .red
        case .cooldown: return .yellow
        }
    }

    private var statusTitle: String {
        switch state.mode {
        case .disarmed: return "Disarmed"
        case .arming(let rem):
            return rem > 0 ? "Arming in \(rem)s..." : "Calibrating..."
        case .armed:
            return state.onlyWhenLidOpen && !state.isLidOpen ? "Paused (Lid Closed)" : "Armed & Watching"
        case .triggered:
            return "MOTION DETECTED!"
        case .cooldown(let rem):
            return "Re-arming in \(rem)s..."
        }
    }

    private var statusSubtitle: String {
        switch state.mode {
        case .disarmed:
            return state.capabilities.statusMessage
        case .arming:
            return "Take your hands off the MacBook while TouchGuard calibrates."
        case .armed:
            if state.onlyWhenLidOpen && !state.isLidOpen {
                return "Alarm suppressed until the lid is opened."
            }
            return "Listening for taps, lifts, tilts, or lid movement."
        case .triggered(let reason, _):
            return "Triggered by \(reason) — press Disarm or Space to stop."
        case .cooldown:
            return "Settling after alarm vibration before resuming watch."
        }
    }

    private var statusSymbol: String {
        switch state.mode {
        case .disarmed: return "shield.slash"
        case .arming: return "timer"
        case .armed: return "shield.checkered"
        case .triggered: return "exclamationmark.shield.fill"
        case .cooldown: return "arrow.clockwise.circle"
        }
    }

    // MARK: - Hero Status Card

    private var heroCard: some View {
        HStack(spacing: 18) {
            TimelineView(.animation(minimumInterval: 1.0 / 30.0, paused: !isPulsing)) { timeline in
                let t = timeline.date.timeIntervalSinceReferenceDate
                let wave = isPulsing ? (0.5 + 0.5 * sin(t * (isTriggered ? 8.0 : 2.6))) : 0.0
                ZStack {
                    Circle()
                        .fill(accentColor.opacity(0.16))
                        .frame(width: 78, height: 78)
                        .scaleEffect(isPulsing ? (0.95 + wave * 0.23) : 1.0)
                        .opacity(isPulsing ? (0.95 - wave * 0.50) : 0.7)

                    Circle()
                        .fill(accentColor.opacity(0.24))
                        .frame(width: 62, height: 62)

                    Image(systemName: statusSymbol)
                        .font(.system(size: 30, weight: .semibold))
                        .foregroundStyle(accentColor)
                        .symbolRenderingMode(.hierarchical)
                }
            }

            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 8) {
                    Text(statusTitle)
                        .font(.title2.bold())
                        .foregroundStyle(isTriggered ? .red : .primary)

                    if state.triggerCount > 0 {
                        Text("\(state.triggerCount) alert\(state.triggerCount == 1 ? "" : "s")")
                            .font(.caption.weight(.semibold))
                            .padding(.horizontal, 7)
                            .padding(.vertical, 2)
                            .background(Color.red.opacity(0.16), in: Capsule())
                            .foregroundStyle(.red)
                    }
                }

                Text(statusSubtitle)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }

            Spacer()

            Button(action: { state.toggleArm() }) {
                Label(buttonTitle, systemImage: buttonSymbol)
                    .font(.headline)
                    .frame(minWidth: 112)
                    .padding(.vertical, 6)
            }
            .buttonStyle(.borderedProminent)
            .tint(buttonTint)
            .controlSize(.large)
            .keyboardShortcut(.space, modifiers: [])
            .disabled(!state.capabilities.hasAccelerometer && state.mode == .disarmed)
        }
        .padding(18)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .stroke(isTriggered ? Color.red.opacity(0.75) : accentColor.opacity(0.25), lineWidth: isTriggered ? 2 : 1)
        )
    }

    private var isPulsing: Bool {
        switch state.mode {
        case .armed, .triggered, .arming: return true
        default: return false
        }
    }

    private var isTriggered: Bool {
        if case .triggered = state.mode { return true }
        return false
    }

    private var buttonTitle: String {
        switch state.mode {
        case .disarmed: return "Arm"
        case .arming: return "Cancel"
        case .triggered: return "Stop Alarm"
        case .armed, .cooldown: return "Disarm"
        }
    }

    private var buttonSymbol: String {
        switch state.mode {
        case .disarmed: return "lock.shield"
        case .triggered: return "speaker.slash.fill"
        default: return "xmark.shield"
        }
    }

    private var buttonTint: Color {
        switch state.mode {
        case .disarmed: return .accentColor
        case .triggered: return .red
        case .arming: return .orange
        default: return .secondary
        }
    }

    // MARK: - Live Motion Monitor Card

    private var liveMonitorCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Label("Live Accelerometer", systemImage: "waveform.path.ecg")
                    .font(.headline)

                Spacer()

                if state.snapshot.sampleRateHz > 1 {
                    Text(String(format: "%.0f Hz", state.snapshot.sampleRateHz))
                        .font(.caption.monospacedDigit())
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background(Color.secondary.opacity(0.14), in: Capsule())
                        .foregroundStyle(.secondary)
                }

                if let lid = state.snapshot.lidAngle {
                    Label(String(format: "%.0f° • %@", lid, lid >= 15 ? "Open" : "Closed"),
                          systemImage: lid >= 15 ? "laptopcomputer" : "laptopcomputer.slash")
                        .font(.caption.monospacedDigit())
                        .padding(.horizontal, 8)
                        .padding(.vertical, 3)
                        .background((lid >= 15 ? Color.green : Color.orange).opacity(0.14), in: Capsule())
                        .foregroundStyle(lid >= 15 ? .green : .orange)
                }
            }

            // Rolling waveform with live threshold line
            WaveformView(
                samples: state.waveform,
                thresholdG: state.thresholdG,
                isTriggered: isTriggered
            )
            .frame(height: 92)
            .background(Color.primary.opacity(0.06), in: RoundedRectangle(cornerRadius: 10, style: .continuous))

            // Metrics Row
            HStack(spacing: 10) {
                metricPill(
                    title: "Motion Δg",
                    value: String(format: "%.4f g", state.snapshot.deltaG),
                    highlight: state.snapshot.deltaG >= state.thresholdG ? .red : .primary
                )
                metricPill(
                    title: "Peak",
                    value: String(format: "%.4f g", state.sessionPeakG),
                    highlight: .secondary
                )
                metricPill(
                    title: "Tilt",
                    value: String(format: "%.1f°", state.snapshot.tiltDegrees),
                    highlight: state.snapshot.tiltDegrees >= state.tiltThresholdDeg && state.mode == .armed ? .red : .primary
                )
                if state.capabilities.hasGyroscope {
                    metricPill(
                        title: "Gyro",
                        value: String(format: "%.1f°/s", state.snapshot.gyroDPS),
                        highlight: .primary
                    )
                }
            }

            // Raw X/Y/Z axis strip + reset peak button
            HStack {
                Text(String(format: "X %+.3fg   Y %+.3fg   Z %+.3fg",
                            state.snapshot.accel.x,
                            state.snapshot.accel.y,
                            state.snapshot.accel.z))
                    .font(.caption.monospaced())
                    .foregroundStyle(.secondary)

                Spacer()

                Button("Reset Peak") { state.resetPeak() }
                    .font(.caption)
                    .buttonStyle(.borderless)
            }
        }
        .padding(16)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
    }

    private func metricPill(title: String, value: String, highlight: Color) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title)
                .font(.caption2)
                .foregroundStyle(.secondary)
            Text(value)
                .font(.system(.subheadline, design: .monospaced).weight(.semibold))
                .foregroundStyle(highlight)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 10)
        .padding(.vertical, 6)
        .background(Color.secondary.opacity(0.08), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
    }

    // MARK: - Controls Card

    private var controlsCard: some View {
        VStack(alignment: .leading, spacing: 16) {
            // Sensitivity Presets
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    Label("Touch Sensitivity", systemImage: "hand.tap.fill")
                        .font(.headline)
                    Spacer()
                    Text(String(format: "Threshold: %.3f g", state.thresholdG))
                        .font(.caption.monospacedDigit())
                        .foregroundStyle(.secondary)
                }

                HStack(spacing: 8) {
                    ForEach(SensitivityPreset.allCases) { preset in
                        let selected = SensitivityPreset.closest(to: state.thresholdG) == preset
                        Button(preset.rawValue) {
                            state.applyPreset(preset)
                        }
                        .buttonStyle(.bordered)
                        .tint(selected ? .accentColor : .secondary)
                        .font(.subheadline.weight(selected ? .semibold : .regular))
                        .frame(maxWidth: .infinity)
                    }
                }

                HStack(spacing: 10) {
                    Text("More")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Slider(value: $state.thresholdG, in: 0.008...0.200, step: 0.002)
                    Text("Less")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }

                if let active = SensitivityPreset.closest(to: state.thresholdG) {
                    Text(active.hint)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }

            Divider()

            // Alarm Sound & Volume
            VStack(alignment: .leading, spacing: 10) {
                Label("Alarm Sound", systemImage: "speaker.wave.3.fill")
                    .font(.headline)

                HStack(spacing: 10) {
                    Picker("Sound", selection: $state.selectedSound) {
                        ForEach(AlarmSound.allCases) { sound in
                            Label(sound.rawValue, systemImage: sound.symbol).tag(sound)
                        }
                    }
                    .labelsHidden()
                    .frame(maxWidth: .infinity)

                    Button {
                        state.previewSound()
                    } label: {
                        Label(state.isPreviewingSound ? "Stop" : "Test Sound",
                              systemImage: state.isPreviewingSound ? "stop.fill" : "play.fill")
                            .frame(minWidth: 96)
                    }
                    .buttonStyle(.bordered)
                }

                Text(state.selectedSound.subtitle)
                    .font(.caption)
                    .foregroundStyle(.secondary)

                HStack(spacing: 10) {
                    Image(systemName: "speaker.fill")
                        .foregroundStyle(.secondary)
                    Slider(value: $state.volume, in: 0.1...1.0)
                    Text("\(Int(state.volume * 100))%")
                        .font(.caption.monospacedDigit())
                        .frame(width: 38, alignment: .trailing)
                }

                HStack(spacing: 16) {
                    Picker("Arm Delay", selection: $state.armingDelaySeconds) {
                        Text("Instant").tag(0)
                        Text("3 sec").tag(3)
                        Text("5 sec").tag(5)
                        Text("10 sec").tag(10)
                    }
                    .frame(maxWidth: .infinity)

                    if !state.continuousAlarm {
                        Picker("Burst", selection: $state.burstDurationSeconds) {
                            Text("3 sec").tag(3.0)
                            Text("5 sec").tag(5.0)
                            Text("10 sec").tag(10.0)
                            Text("20 sec").tag(20.0)
                        }
                        .frame(maxWidth: .infinity)
                    }
                }
            }

            Divider()

            // Behavior Toggles
            VStack(alignment: .leading, spacing: 8) {
                Toggle("Ring continuously until I disarm", isOn: $state.continuousAlarm)

                if state.capabilities.hasLidAngleSensor {
                    Toggle("Only trigger while MacBook lid is open", isOn: $state.onlyWhenLidOpen)
                    Toggle("Also trigger if someone moves the lid", isOn: $state.triggerOnLidMove)
                }

                if state.capabilities.hasGyroscope {
                    Toggle("Also trigger on rotational lift (Gyroscope)", isOn: $state.triggerOnGyro)
                }

                Toggle("Override Mac mute & boost system volume during alarm", isOn: $state.overrideSystemVolume)
                Toggle("Lock display immediately when triggered", isOn: $state.lockScreenOnTrigger)
            }
            .font(.subheadline)
        }
        .padding(16)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
    }

    // MARK: - Activity Log Card

    private var activityLogCard: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Label("Activity Log", systemImage: "list.bullet.rectangle")
                    .font(.headline)
                Spacer()
                Button("Clear") { state.clearLogs() }
                    .font(.caption)
                    .buttonStyle(.borderless)
                    .disabled(state.logs.isEmpty)
            }

            if state.logs.isEmpty {
                Text("No events yet.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, alignment: .center)
                    .padding(.vertical, 12)
            } else {
                VStack(alignment: .leading, spacing: 4) {
                    ForEach(state.logs.prefix(12)) { event in
                        HStack(alignment: .top, spacing: 8) {
                            Text(Self.timeFormatter.string(from: event.timestamp))
                                .font(.caption.monospaced())
                                .foregroundStyle(.secondary)
                            Text(event.message)
                                .font(.caption)
                                .foregroundStyle(event.isAlert ? .red : .primary)
                            Spacer()
                        }
                    }
                }
            }
        }
        .padding(16)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
    }
}

// MARK: - Rolling Waveform Graph

struct WaveformView: View {
    let samples: [Double]
    let thresholdG: Double
    let isTriggered: Bool

    var body: some View {
        Canvas { context, size in
            guard samples.count > 1 else { return }

            // Dynamic vertical scale that always comfortably displays the threshold line
            let maxSample = samples.max() ?? 0
            let scaleMax = max(thresholdG * 1.8, maxSample * 1.15, 0.04)

            // Subtle baseline grid lines (adapts to Light & Dark mode)
            for frac in [0.25, 0.5, 0.75] {
                let y = size.height * (1.0 - frac)
                var grid = Path()
                grid.move(to: CGPoint(x: 0, y: y))
                grid.addLine(to: CGPoint(x: size.width, y: y))
                context.stroke(grid, with: .color(.primary.opacity(0.08)), lineWidth: 1)
            }

            // Threshold dashed line
            let threshY = size.height * (1.0 - min(1.0, thresholdG / scaleMax))
            var threshLine = Path()
            threshLine.move(to: CGPoint(x: 0, y: threshY))
            threshLine.addLine(to: CGPoint(x: size.width, y: threshY))
            context.stroke(
                threshLine,
                with: .color(Color.orange.opacity(0.85)),
                style: StrokeStyle(lineWidth: 1.5, dash: [5, 4])
            )

            // Threshold label
            let label = Text(String(format: "Trigger %.3fg", thresholdG))
                .font(.system(size: 10, design: .monospaced))
                .foregroundColor(.orange)
            context.draw(label, at: CGPoint(x: 62, y: max(9, threshY - 9)))

            // Waveform path
            let stepX = size.width / CGFloat(samples.count - 1)
            var linePath = Path()
            var fillPath = Path()

            for (i, val) in samples.enumerated() {
                let x = CGFloat(i) * stepX
                let clamped = min(1.0, max(0.0, val / scaleMax))
                let y = size.height - clamped * (size.height - 6) - 2
                if i == 0 {
                    linePath.move(to: CGPoint(x: x, y: y))
                    fillPath.move(to: CGPoint(x: x, y: size.height))
                    fillPath.addLine(to: CGPoint(x: x, y: y))
                } else {
                    linePath.addLine(to: CGPoint(x: x, y: y))
                    fillPath.addLine(to: CGPoint(x: x, y: y))
                }
            }
            fillPath.addLine(to: CGPoint(x: size.width, y: size.height))
            fillPath.closeSubpath()

            let strokeColor: Color = isTriggered ? .red : .green
            context.fill(
                fillPath,
                with: .linearGradient(
                    Gradient(colors: [strokeColor.opacity(0.38), strokeColor.opacity(0.03)]),
                    startPoint: CGPoint(x: 0, y: 0),
                    endPoint: CGPoint(x: 0, y: size.height)
                )
            )
            context.stroke(linePath, with: .color(strokeColor), lineWidth: 2)
        }
    }
}
