import Foundation
import AVFoundation

enum AlarmSound: String, CaseIterable, Identifiable, Codable {
    case siren = "Siren"
    case carAlarm = "Car Alarm"
    case piezoBeep = "Piezo Beep"
    case sonarAlert = "Sonar Alert"
    case gentleChime = "Gentle Chime"

    var id: String { rawValue }

    var symbol: String {
        switch self {
        case .siren: return "light.beacon.max.fill"
        case .carAlarm: return "car.fill"
        case .piezoBeep: return "waveform.path.ecg"
        case .sonarAlert: return "dot.radiowaves.left.and.right"
        case .gentleChime: return "bell.fill"
        }
    }

    var subtitle: String {
        switch self {
        case .siren: return "Classic sweeping security siren"
        case .carAlarm: return "Rapid alternating warning chirps"
        case .piezoBeep: return "Sharp high-visibility alarm beeps"
        case .sonarAlert: return "Urgent pulsing radar tone"
        case .gentleChime: return "Polite chime for quiet testing"
        }
    }
}

/// Generates crisp, zero-dependency alarm audio using AVAudioEngine.
/// Optionally overrides system mute/volume during an active alarm and restores it cleanly afterward.
final class AlarmSoundManager {
    private let engine = AVAudioEngine()
    private let player = AVAudioPlayerNode()
    private let sampleRate: Double = 44100.0
    private var audioFormat: AVAudioFormat!
    private var isEngineConfigured = false
    private var stopWorkItem: DispatchWorkItem?
    private var savedVolumeState: (volume: Int, muted: Bool)?
    private(set) var isPlaying = false

    init() {
        audioFormat = AVAudioFormat(standardFormatWithSampleRate: sampleRate, channels: 2)
    }

    private func ensureEngine() {
        if !isEngineConfigured {
            engine.attach(player)
            engine.connect(player, to: engine.mainMixerNode, format: audioFormat)
            isEngineConfigured = true
        }
        if !engine.isRunning {
            do {
                try engine.start()
            } catch {
                // Retry after resetting if audio output device changed
                engine.reset()
                try? engine.start()
            }
        }
    }

    func preview(sound: AlarmSound, volume: Float) {
        stop(restoreVolume: true)
        ensureEngine()
        guard let buffer = makeBuffer(for: sound, duration: 1.4) else { return }
        player.volume = max(0.0, min(1.0, volume))
        isPlaying = true
        player.scheduleBuffer(buffer, at: nil, options: []) { [weak self] in
            DispatchQueue.main.async {
                self?.isPlaying = false
            }
        }
        player.play()
    }

    func startAlarm(
        sound: AlarmSound,
        volume: Float,
        continuous: Bool,
        burstDuration: TimeInterval,
        overrideSystemVolume: Bool,
        onFinished: (() -> Void)? = nil
    ) {
        stop(restoreVolume: false)

        if overrideSystemVolume {
            saveAndBoostSystemVolume()
        }

        ensureEngine()
        guard let buffer = makeBuffer(for: sound, duration: loopCycleDuration(for: sound)) else {
            return
        }

        player.volume = max(0.0, min(1.0, volume))
        isPlaying = true
        player.scheduleBuffer(buffer, at: nil, options: .loops, completionHandler: nil)
        player.play()

        if !continuous {
            let work = DispatchWorkItem { [weak self] in
                guard let self else { return }
                self.stop(restoreVolume: true)
                onFinished?()
            }
            stopWorkItem = work
            DispatchQueue.main.asyncAfter(deadline: .now() + max(1.0, burstDuration), execute: work)
        }
    }

    func stop(restoreVolume: Bool = true) {
        stopWorkItem?.cancel()
        stopWorkItem = nil
        if isEngineConfigured {
            player.stop()
        }
        isPlaying = false
        if restoreVolume {
            restoreSystemVolumeIfNeeded()
        }
    }

    deinit {
        stop(restoreVolume: true)
        if isEngineConfigured && engine.isRunning {
            engine.stop()
        }
    }

    // MARK: - Procedural Waveform Synthesis

    private func loopCycleDuration(for sound: AlarmSound) -> Double {
        switch sound {
        case .siren: return 1.6
        case .carAlarm: return 1.2
        case .piezoBeep: return 0.9
        case .sonarAlert: return 1.0
        case .gentleChime: return 1.4
        }
    }

    private func makeBuffer(for sound: AlarmSound, duration: Double) -> AVAudioPCMBuffer? {
        let frameCount = AVAudioFrameCount(sampleRate * duration)
        guard let buffer = AVAudioPCMBuffer(pcmFormat: audioFormat, frameCapacity: frameCount) else {
            return nil
        }
        buffer.frameLength = frameCount
        guard let left = buffer.floatChannelData?[0],
              let right = buffer.floatChannelData?[1] else {
            return nil
        }

        var phase: Double = 0.0
        let twoPi = 2.0 * Double.pi

        for i in 0..<Int(frameCount) {
            let t = Double(i) / sampleRate
            var sample: Double = 0.0

            switch sound {
            case .siren:
                // Smooth wailing security siren (650 Hz <-> 1480 Hz)
                let sweep = 0.5 - 0.5 * cos(twoPi * t / 0.8)
                let freq = 650.0 + sweep * 830.0
                phase += twoPi * freq / sampleRate
                sample = (sin(phase) * 0.72 + sin(phase * 2.0) * 0.16 + sin(phase * 3.0) * 0.08)

            case .carAlarm:
                // Aggressive alternating dual-tone chirp
                let cycle = t.truncatingRemainder(dividingBy: 0.3)
                let freq: Double = cycle < 0.15 ? 880.0 : 1244.0
                phase += twoPi * freq / sampleRate
                let raw = tanh((sin(phase) + 0.3 * sin(phase * 3.0)) * 1.4)
                let env: Double = (cycle < 0.135 || (cycle >= 0.15 && cycle < 0.285)) ? 1.0 : 0.15
                sample = raw * 0.65 * env

            case .piezoBeep:
                // Crisp triple-beep piezo alarm
                let sub = t.truncatingRemainder(dividingBy: 0.9)
                let inBeep = (sub < 0.14) || (sub >= 0.22 && sub < 0.36) || (sub >= 0.44 && sub < 0.58)
                phase += twoPi * 2350.0 / sampleRate
                if inBeep {
                    let localT = sub.truncatingRemainder(dividingBy: 0.22)
                    let attack = min(1.0, localT / 0.008)
                    let release = min(1.0, max(0.0, (0.14 - localT) / 0.012))
                    let env = min(attack, release)
                    sample = (sin(phase) * 0.7 + sin(phase * 2.0) * 0.18) * env
                }

            case .sonarAlert:
                // Resonant urgent pulse
                let sub = t.truncatingRemainder(dividingBy: 0.5)
                let env = exp(-sub * 7.5)
                let freq = 1046.5 + 180.0 * exp(-sub * 18.0)
                phase += twoPi * freq / sampleRate
                sample = (sin(phase) * 0.72 + sin(phase * 1.5) * 0.18) * env

            case .gentleChime:
                // Friendly harmonic bell (two notes)
                let first = exp(-t * 4.0) * (sin(twoPi * 783.99 * t) * 0.5 + sin(twoPi * 1567.98 * t) * 0.16)
                let t2 = t - 0.28
                let second = t2 > 0 ? exp(-t2 * 3.8) * (sin(twoPi * 1046.50 * t2) * 0.55 + sin(twoPi * 2093.0 * t2) * 0.14) : 0.0
                sample = (first + second) * 0.72
            }

            // Tiny loop-edge fade to prevent clicks
            let edgeFrames = 64
            var edge = 1.0
            if i < edgeFrames {
                edge = Double(i) / Double(edgeFrames)
            } else if i >= Int(frameCount) - edgeFrames {
                edge = Double(Int(frameCount) - 1 - i) / Double(edgeFrames)
            }

            let out = Float(max(-0.95, min(0.95, sample * edge)))
            left[i] = out
            right[i] = out
        }

        return buffer
    }

    // MARK: - Optional System Volume Boost / Restore

    private func saveAndBoostSystemVolume() {
        if savedVolumeState == nil {
            if let state = runAppleScript("get {output volume, output muted} of (get volume settings)") {
                let cleaned = state.trimmingCharacters(in: .whitespacesAndNewlines)
                let parts = cleaned.split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) }
                if parts.count == 2, let vol = Int(parts[0]) {
                    let muted = (parts[1].lowercased() == "true")
                    savedVolumeState = (vol, muted)
                }
            }
        }
        _ = runAppleScript("set volume output muted false output volume 100")
    }

    private func restoreSystemVolumeIfNeeded() {
        guard let prev = savedVolumeState else { return }
        savedVolumeState = nil
        _ = runAppleScript("set volume output volume \(prev.volume) output muted \(prev.muted ? "true" : "false")")
    }

    private func runAppleScript(_ script: String) -> String? {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/osascript")
        process.arguments = ["-e", script]
        let pipe = Pipe()
        process.standardOutput = pipe
        process.standardError = Pipe()
        do {
            try process.run()
            process.waitUntilExit()
            let data = pipe.fileHandleForReading.readDataToEndOfFile()
            return String(data: data, encoding: .utf8)
        } catch {
            return nil
        }
    }
}
