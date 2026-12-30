import Foundation
import SwiftUI
import Combine

enum GuardMode: Equatable {
    case disarmed
    case arming(remaining: Int)
    case armed
    case triggered(reason: String, peakG: Double)
    case cooldown(remaining: Int)

    var isProtected: Bool {
        switch self {
        case .armed, .triggered, .cooldown: return true
        default: return false
        }
    }
}

enum SensitivityPreset: String, CaseIterable, Identifiable {
    case feather = "Feather"
    case sensitive = "Sensitive"
    case balanced = "Balanced"
    case firm = "Firm"

    var id: String { rawValue }

    var thresholdG: Double {
        switch self {
        case .feather: return 0.012
        case .sensitive: return 0.025
        case .balanced: return 0.055
        case .firm: return 0.120
        }
    }

    var tiltThresholdDeg: Double {
        switch self {
        case .feather: return 1.2
        case .sensitive: return 2.2
        case .balanced: return 4.0
        case .firm: return 8.0
        }
    }

    var gyroThresholdDPS: Double {
        switch self {
        case .feather: return 3.0
        case .sensitive: return 6.0
        case .balanced: return 12.0
        case .firm: return 25.0
        }
    }

    var lidThresholdDeg: Double {
        switch self {
        case .feather: return 2.0
        case .sensitive: return 3.5
        case .balanced: return 6.0
        case .firm: return 12.0
        }
    }

    var hint: String {
        switch self {
        case .feather: return "Light finger touch or faint table bump"
        case .sensitive: return "Desk tap, key press, or gentle nudge"
        case .balanced: return "Firm tap, lid touch, or slight lift"
        case .firm: return "Picking up or tilting the MacBook"
        }
    }

    static func closest(to thresholdG: Double) -> SensitivityPreset? {
        for preset in allCases where abs(preset.thresholdG - thresholdG) < 0.002 {
            return preset
        }
        return nil
    }
}

struct ActivityEvent: Identifiable {
    let id = UUID()
    let timestamp: Date
    let message: String
    let isAlert: Bool
}

@MainActor
final class GuardState: ObservableObject {
    // MARK: - Live Sensor Telemetry
    @Published var mode: GuardMode = .disarmed
    @Published var capabilities = SensorCapabilities()
    @Published var snapshot = MotionSnapshot()
    @Published var waveform: [Double] = Array(repeating: 0, count: 90)
    @Published var sessionPeakG: Double = 0
    @Published var triggerCount: Int = 0
    @Published var calibratedNoiseFloorG: Double = 0
    @Published var lastTriggerTime: Date?
    @Published var logs: [ActivityEvent] = []
    @Published var isPreviewingSound = false

    // MARK: - Persistent User Settings
    @Published var thresholdG: Double {
        didSet { defaults.set(thresholdG, forKey: Keys.thresholdG) }
    }
    @Published var selectedSound: AlarmSound {
        didSet { defaults.set(selectedSound.rawValue, forKey: Keys.selectedSound) }
    }
    @Published var volume: Double {
        didSet { defaults.set(volume, forKey: Keys.volume) }
    }
    @Published var continuousAlarm: Bool {
        didSet { defaults.set(continuousAlarm, forKey: Keys.continuousAlarm) }
    }
    @Published var burstDurationSeconds: Double {
        didSet { defaults.set(burstDurationSeconds, forKey: Keys.burstDurationSeconds) }
    }
    @Published var armingDelaySeconds: Int {
        didSet { defaults.set(armingDelaySeconds, forKey: Keys.armingDelaySeconds) }
    }
    @Published var onlyWhenLidOpen: Bool {
        didSet { defaults.set(onlyWhenLidOpen, forKey: Keys.onlyWhenLidOpen) }
    }
    @Published var triggerOnLidMove: Bool {
        didSet { defaults.set(triggerOnLidMove, forKey: Keys.triggerOnLidMove) }
    }
    @Published var triggerOnGyro: Bool {
        didSet { defaults.set(triggerOnGyro, forKey: Keys.triggerOnGyro) }
    }
    @Published var overrideSystemVolume: Bool {
        didSet { defaults.set(overrideSystemVolume, forKey: Keys.overrideSystemVolume) }
    }
    @Published var lockScreenOnTrigger: Bool {
        didSet { defaults.set(lockScreenOnTrigger, forKey: Keys.lockScreenOnTrigger) }
    }

    // Derived thresholds scaled smoothly from the slider
    var tiltThresholdDeg: Double { max(0.8, min(15.0, thresholdG * 72.0)) }
    var gyroThresholdDPS: Double { max(2.0, min(40.0, thresholdG * 220.0)) }
    var lidThresholdDeg: Double { max(1.5, min(20.0, thresholdG * 100.0)) }

    var isLidOpen: Bool {
        guard let angle = snapshot.lidAngle else { return true }
        return angle >= 15.0
    }

    private let defaults = UserDefaults.standard
    private let sensorManager = MotionSensorManager()
    private let soundManager = AlarmSoundManager()
    private var countdownTimer: Timer?
    private var armedSince: Date?

    private enum Keys {
        static let thresholdG = "touchguard.thresholdG"
        static let selectedSound = "touchguard.selectedSound"
        static let volume = "touchguard.volume"
        static let continuousAlarm = "touchguard.continuousAlarm"
        static let burstDurationSeconds = "touchguard.burstDurationSeconds"
        static let armingDelaySeconds = "touchguard.armingDelaySeconds"
        static let onlyWhenLidOpen = "touchguard.onlyWhenLidOpen"
        static let triggerOnLidMove = "touchguard.triggerOnLidMove"
        static let triggerOnGyro = "touchguard.triggerOnGyro"
        static let overrideSystemVolume = "touchguard.overrideSystemVolume"
        static let lockScreenOnTrigger = "touchguard.lockScreenOnTrigger"
    }

    init() {
        let d = UserDefaults.standard
        self.thresholdG = d.object(forKey: Keys.thresholdG) as? Double ?? SensitivityPreset.sensitive.thresholdG
        if let raw = d.string(forKey: Keys.selectedSound), let s = AlarmSound(rawValue: raw) {
            self.selectedSound = s
        } else {
            self.selectedSound = .siren
        }
        self.volume = d.object(forKey: Keys.volume) as? Double ?? 0.70
        self.continuousAlarm = d.object(forKey: Keys.continuousAlarm) as? Bool ?? false
        self.burstDurationSeconds = d.object(forKey: Keys.burstDurationSeconds) as? Double ?? 5.0
        self.armingDelaySeconds = d.object(forKey: Keys.armingDelaySeconds) as? Int ?? 5
        self.onlyWhenLidOpen = d.object(forKey: Keys.onlyWhenLidOpen) as? Bool ?? true
        self.triggerOnLidMove = d.object(forKey: Keys.triggerOnLidMove) as? Bool ?? true
        self.triggerOnGyro = d.object(forKey: Keys.triggerOnGyro) as? Bool ?? true
        self.overrideSystemVolume = d.object(forKey: Keys.overrideSystemVolume) as? Bool ?? false
        self.lockScreenOnTrigger = d.object(forKey: Keys.lockScreenOnTrigger) as? Bool ?? false

        wireSensors()
        sensorManager.start()
        appendLog("TouchGuard started — initializing sensors...")
    }

    private func wireSensors() {
        sensorManager.onCapabilities = { [weak self] caps in
            Task { @MainActor in
                guard let self else { return }
                self.capabilities = caps
                self.appendLog(caps.statusMessage)
            }
        }

        sensorManager.onSnapshot = { [weak self] snap in
            Task { @MainActor in
                self?.processSnapshot(snap)
            }
        }
    }

    // MARK: - Actions

    func toggleArm() {
        switch mode {
        case .disarmed:
            arm()
        case .arming, .armed, .triggered, .cooldown:
            disarm()
        }
    }

    func arm() {
        guard capabilities.hasAccelerometer else {
            appendLog("Cannot arm — internal accelerometer not detected.", isAlert: true)
            return
        }

        countdownTimer?.invalidate()
        soundManager.stop(restoreVolume: true)
        isPreviewingSound = false
        sessionPeakG = 0

        if armingDelaySeconds <= 0 {
            sensorManager.beginCalibration()
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) { [weak self] in
                guard let self, case .arming = self.mode else { return }
                self.enterArmedState()
            }
            mode = .arming(remaining: 0)
            appendLog("Calibrating resting position...")
            return
        }

        var remaining = armingDelaySeconds
        mode = .arming(remaining: remaining)
        appendLog("Arming in \(remaining)s — hands off the MacBook.")

        // Start collecting calibration samples during the final 2 seconds
        if remaining <= 2 {
            sensorManager.beginCalibration()
        }

        countdownTimer = Timer.scheduledTimer(withTimeInterval: 1.0, repeats: true) { [weak self] timer in
            Task { @MainActor in
                guard let self else {
                    timer.invalidate()
                    return
                }
                remaining -= 1
                if remaining == 2 {
                    self.sensorManager.beginCalibration()
                }
                if remaining <= 0 {
                    timer.invalidate()
                    self.countdownTimer = nil
                    self.enterArmedState()
                } else {
                    self.mode = .arming(remaining: remaining)
                }
            }
        }
    }

    private func enterArmedState() {
        let noiseFloor = sensorManager.finishCalibrationAndLockBaseline()
        calibratedNoiseFloorG = noiseFloor
        armedSince = Date()
        mode = .armed

        if let lid = snapshot.lidAngle {
            appendLog(String(format: "Armed & watching (noise floor %.4fg, lid %.0f°).", noiseFloor, lid))
        } else {
            appendLog(String(format: "Armed & watching (noise floor %.4fg).", noiseFloor))
        }
    }

    func disarm() {
        countdownTimer?.invalidate()
        countdownTimer = nil
        soundManager.stop(restoreVolume: true)
        isPreviewingSound = false
        sensorManager.clearArmedBaseline()
        armedSince = nil
        if mode != .disarmed {
            mode = .disarmed
            appendLog("Disarmed.")
        }
    }

    func applyPreset(_ preset: SensitivityPreset) {
        thresholdG = preset.thresholdG
        appendLog("Sensitivity set to \(preset.rawValue) (\(String(format: "%.3fg", preset.thresholdG))).")
    }

    func previewSound() {
        if isPreviewingSound {
            soundManager.stop(restoreVolume: true)
            isPreviewingSound = false
            return
        }
        if case .triggered = mode { return }

        isPreviewingSound = true
        soundManager.preview(sound: selectedSound, volume: Float(volume))
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.55) { [weak self] in
            self?.isPreviewingSound = false
        }
    }

    func clearLogs() {
        logs.removeAll()
    }

    func resetPeak() {
        sessionPeakG = 0
    }

    func shutdown() {
        countdownTimer?.invalidate()
        countdownTimer = nil
        soundManager.stop(restoreVolume: true)
        sensorManager.stop()
    }

    // MARK: - Sensor Evaluation

    private func processSnapshot(_ snap: MotionSnapshot) {
        snapshot = snap

        // Shift waveform history
        waveform.append(snap.deltaG)
        if waveform.count > 90 {
            waveform.removeFirst(waveform.count - 90)
        }

        if snap.deltaG > sessionPeakG {
            sessionPeakG = snap.deltaG
        }

        // Only evaluate triggers while actively armed (and after brief 0.25s settle grace)
        guard mode == .armed else { return }
        if let since = armedSince, Date().timeIntervalSince(since) < 0.25 { return }

        // Respect "Only while lid is open" setting
        if onlyWhenLidOpen && !isLidOpen {
            return
        }

        var reason: String?
        if snap.deltaG >= thresholdG {
            reason = String(format: "Touch/Bump (%.3fg)", snap.deltaG)
        } else if snap.tiltDegrees >= tiltThresholdDeg {
            reason = String(format: "Tilt/Lift (%.1f°)", snap.tiltDegrees)
        } else if triggerOnLidMove && capabilities.hasLidAngleSensor && snap.lidDeltaDegrees >= lidThresholdDeg {
            reason = String(format: "Lid Moved (%.0f°)", snap.lidDeltaDegrees)
        } else if triggerOnGyro && capabilities.hasGyroscope && snap.gyroDPS >= gyroThresholdDPS {
            reason = String(format: "Rotation (%.1f°/s)", snap.gyroDPS)
        }

        if let reason {
            triggerAlarm(reason: reason, peakG: snap.deltaG)
        }
    }

    private func triggerAlarm(reason: String, peakG: Double) {
        triggerCount += 1
        lastTriggerTime = Date()
        mode = .triggered(reason: reason, peakG: peakG)
        appendLog("ALERT — \(reason)!", isAlert: true)

        if lockScreenOnTrigger {
            lockDisplayNow()
        }

        soundManager.startAlarm(
            sound: selectedSound,
            volume: Float(volume),
            continuous: continuousAlarm,
            burstDuration: burstDurationSeconds,
            overrideSystemVolume: overrideSystemVolume
        ) { [weak self] in
            Task { @MainActor in
                guard let self, case .triggered = self.mode else { return }
                self.enterCooldown()
            }
        }
    }

    private func enterCooldown() {
        // Brief 2s cooldown after speaker playback stops so chassis vibration doesn't re-trigger
        var remaining = 2
        mode = .cooldown(remaining: remaining)
        countdownTimer?.invalidate()
        countdownTimer = Timer.scheduledTimer(withTimeInterval: 1.0, repeats: true) { [weak self] timer in
            Task { @MainActor in
                guard let self else {
                    timer.invalidate()
                    return
                }
                remaining -= 1
                if remaining <= 0 {
                    timer.invalidate()
                    self.countdownTimer = nil
                    self.enterArmedState()
                } else {
                    self.mode = .cooldown(remaining: remaining)
                }
            }
        }
    }

    private func lockDisplayNow() {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/pmset")
        process.arguments = ["displaysleepnow"]
        try? process.run()
    }

    private func appendLog(_ message: String, isAlert: Bool = false) {
        let event = ActivityEvent(timestamp: Date(), message: message, isAlert: isAlert)
        logs.insert(event, at: 0)
        if logs.count > 60 {
            logs.removeLast(logs.count - 60)
        }
    }
}
