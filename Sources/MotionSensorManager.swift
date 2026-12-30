import Foundation
import IOKit
import IOKit.hid

struct Vector3D: Sendable {
    var x: Double = 0
    var y: Double = 0
    var z: Double = 0

    var magnitude: Double {
        sqrt(x * x + y * y + z * z)
    }

    static func - (lhs: Vector3D, rhs: Vector3D) -> Vector3D {
        Vector3D(x: lhs.x - rhs.x, y: lhs.y - rhs.y, z: lhs.z - rhs.z)
    }

    static func + (lhs: Vector3D, rhs: Vector3D) -> Vector3D {
        Vector3D(x: lhs.x + rhs.x, y: lhs.y + rhs.y, z: lhs.z + rhs.z)
    }

    func scaled(by s: Double) -> Vector3D {
        Vector3D(x: x * s, y: y * s, z: z * s)
    }

    func angleDegrees(to other: Vector3D) -> Double {
        let m1 = magnitude
        let m2 = other.magnitude
        guard m1 > 0.01, m2 > 0.01 else { return 0 }
        let dot = (x * other.x + y * other.y + z * other.z) / (m1 * m2)
        let clamped = max(-1.0, min(1.0, dot))
        return acos(clamped) * 180.0 / .pi
    }
}

struct MotionSnapshot: Sendable {
    var accel: Vector3D = Vector3D()
    var gyro: Vector3D = Vector3D()
    var deltaG: Double = 0          // Instant/peak high-pass acceleration deviation (g)
    var tiltDegrees: Double = 0     // Angle deviation from reference gravity vector (deg)
    var gyroDPS: Double = 0         // Peak rotational speed (deg/s)
    var lidAngle: Double? = nil     // Current lid angle in degrees (nil if unavailable)
    var lidDeltaDegrees: Double = 0 // Deviation from reference lid angle (deg)
    var sampleRateHz: Double = 0
    var timestamp: TimeInterval = 0
    var triggerReason: String? = nil
}

struct SensorCapabilities: Sendable {
    var hasAccelerometer: Bool = false
    var hasGyroscope: Bool = false
    var hasLidAngleSensor: Bool = false
    var statusMessage: String = "Checking sensors..."
}

/// Reads the internal Apple Silicon MEMS accelerometer, gyroscope, and lid-angle sensor
/// directly via IOKit HID (AppleSPUHIDDevice / AppleSPUHIDDriver) with no sudo required.
final class MotionSensorManager: @unchecked Sendable {
    var onSnapshot: ((MotionSnapshot) -> Void)?
    var onCapabilities: ((SensorCapabilities) -> Void)?

    // Thread-safe internal state guarded by lock
    private let lock = NSLock()
    private var sensorThread: Thread?
    private var runLoop: CFRunLoop?
    private var isRunning = false

    private var accelDevice: IOHIDDevice?
    private var gyroDevice: IOHIDDevice?
    private var lidDevice: IOHIDDevice?
    private var accelDriverService: io_service_t = 0
    private var gyroDriverService: io_service_t = 0

    // Raw report buffers must stay alive for the lifetime of the HID callbacks
    private var accelBuffer = [UInt8](repeating: 0, count: 64)
    private var gyroBuffer = [UInt8](repeating: 0, count: 64)

    // Signal processing state (accessed on sensor thread / under lock)
    private var hasGravityBaseline = false
    private var gravityEMA = Vector3D()
    private var referenceGravity: Vector3D?
    private var referenceLidAngle: Double?
    private var lastAccel = Vector3D()
    private var lastGyro = Vector3D()
    private var lastLidAngle: Double?

    // Peak-hold accumulators between UI ticks so brief taps are never missed
    private var windowPeakDeltaG: Double = 0
    private var windowPeakTilt: Double = 0
    private var windowPeakGyro: Double = 0
    private var sampleCounter: Int = 0
    private var rateWindowStart: TimeInterval = 0
    private var measuredRateHz: Double = 0
    private var lastEmitTime: TimeInterval = 0

    // Calibration accumulator
    private var isCalibrating = false
    private var calibSum = Vector3D()
    private var calibCount = 0
    private var calibNoiseMax: Double = 0

    private var capabilities = SensorCapabilities()

    static func probeSensors() -> SensorCapabilities {
        var caps = SensorCapabilities()
        let devices = enumerateSPUDevices()
        for dev in devices {
            if dev.usagePage == 0xFF00 && dev.usage == 3 { caps.hasAccelerometer = true }
            if dev.usagePage == 0xFF00 && dev.usage == 9 { caps.hasGyroscope = true }
            if dev.usagePage == 0x20 && dev.usage == 138 { caps.hasLidAngleSensor = true }
        }
        if caps.hasAccelerometer {
            var extras: [String] = []
            if caps.hasGyroscope { extras.append("Gyro") }
            if caps.hasLidAngleSensor { extras.append("Lid Sensor") }
            caps.statusMessage = extras.isEmpty
                ? "Internal Accelerometer Active"
                : "Accelerometer + \(extras.joined(separator: " + ")) Active"
        } else {
            caps.statusMessage = "Internal accelerometer not detected on this Mac."
        }
        return caps
    }

    func start() {
        lock.lock()
        guard !isRunning else {
            lock.unlock()
            return
        }
        isRunning = true
        lock.unlock()

        let thread = Thread { [weak self] in
            self?.runSensorLoop()
        }
        thread.name = "com.touchguard.sensor-thread"
        thread.qualityOfService = .userInteractive
        sensorThread = thread
        thread.start()
    }

    func stop() {
        lock.lock()
        guard isRunning else {
            lock.unlock()
            return
        }
        isRunning = false
        let rl = runLoop
        lock.unlock()

        if let rl {
            CFRunLoopPerformBlock(rl, CFRunLoopMode.defaultMode.rawValue) { [weak self] in
                self?.teardownDevices()
                CFRunLoopStop(rl)
            }
            CFRunLoopWakeUp(rl)
        }
        sensorThread = nil
    }

    func beginCalibration() {
        lock.lock()
        isCalibrating = true
        calibSum = Vector3D()
        calibCount = 0
        calibNoiseMax = 0
        lock.unlock()
    }

    /// Locks the current resting orientation and lid angle as the baseline for armed detection.
    /// Returns the measured noise floor during calibration (in g).
    @discardableResult
    func finishCalibrationAndLockBaseline() -> Double {
        lock.lock()
        isCalibrating = false
        if calibCount > 0 {
            let avg = calibSum.scaled(by: 1.0 / Double(calibCount))
            referenceGravity = avg
            gravityEMA = avg
            hasGravityBaseline = true
        } else if hasGravityBaseline {
            referenceGravity = gravityEMA
        }
        referenceLidAngle = lastLidAngle
        windowPeakDeltaG = 0
        windowPeakTilt = 0
        windowPeakGyro = 0
        let noiseFloor = calibNoiseMax
        lock.unlock()
        return noiseFloor
    }

    func clearArmedBaseline() {
        lock.lock()
        isCalibrating = false
        referenceGravity = nil
        referenceLidAngle = nil
        windowPeakDeltaG = 0
        windowPeakTilt = 0
        windowPeakGyro = 0
        lock.unlock()
    }

    func currentLidAngle() -> Double? {
        lock.lock()
        defer { lock.unlock() }
        return lastLidAngle
    }

    // MARK: - Private IOKit Loop

    private func runSensorLoop() {
        let rl = CFRunLoopGetCurrent()!
        lock.lock()
        runLoop = rl
        lock.unlock()

        setupDevices(on: rl)

        // Poll lid angle sensor + emit periodic UI snapshots even if accelerometer is absent
        let timer = Timer.scheduledTimer(withTimeInterval: 0.04, repeats: true) { [weak self] _ in
            self?.periodicTick()
        }
        RunLoop.current.add(timer, forMode: .default)

        rateWindowStart = CFAbsoluteTimeGetCurrent()
        lastEmitTime = rateWindowStart

        // Check if stop() was called while starting
        lock.lock()
        let shouldContinue = isRunning
        lock.unlock()
        if shouldContinue {
            CFRunLoopRun()
        }

        timer.invalidate()
        teardownDevices()

        lock.lock()
        runLoop = nil
        lock.unlock()
    }

    private func setupDevices(on rl: CFRunLoop) {
        var caps = SensorCapabilities()

        // 1. Activate SPU HID drivers so they stream reports (~125 Hz -> 8000 us interval)
        accelDriverService = Self.findDriver(usagePage: 0xFF00, usage: 3)
        if accelDriverService != 0 {
            IORegistryEntrySetCFProperty(accelDriverService, "SensorPropertyReportingState" as CFString, 1 as CFNumber)
            IORegistryEntrySetCFProperty(accelDriverService, "SensorPropertyPowerState" as CFString, 1 as CFNumber)
            IORegistryEntrySetCFProperty(accelDriverService, "ReportInterval" as CFString, 8000 as CFNumber)
        }

        gyroDriverService = Self.findDriver(usagePage: 0xFF00, usage: 9)
        if gyroDriverService != 0 {
            IORegistryEntrySetCFProperty(gyroDriverService, "SensorPropertyReportingState" as CFString, 1 as CFNumber)
            IORegistryEntrySetCFProperty(gyroDriverService, "SensorPropertyPowerState" as CFString, 1 as CFNumber)
            IORegistryEntrySetCFProperty(gyroDriverService, "ReportInterval" as CFString, 8000 as CFNumber)
        }

        let context = Unmanaged.passUnretained(self).toOpaque()

        // 2. Open accelerometer HID device (kIOHIDOptionsTypeNone — never seize!)
        if let dev = Self.createHIDDevice(usagePage: 0xFF00, usage: 3) {
            if IOHIDDeviceOpen(dev, IOOptionBits(kIOHIDOptionsTypeNone)) == kIOReturnSuccess {
                accelDevice = dev
                caps.hasAccelerometer = true
                accelBuffer.withUnsafeMutableBufferPointer { buf in
                    guard let base = buf.baseAddress else { return }
                    IOHIDDeviceRegisterInputReportCallback(
                        dev,
                        base,
                        buf.count,
                        accelReportCallback,
                        context
                    )
                }
                IOHIDDeviceScheduleWithRunLoop(dev, rl, CFRunLoopMode.defaultMode.rawValue)
            }
        }

        // 3. Open gyroscope HID device (optional secondary sensor)
        if let dev = Self.createHIDDevice(usagePage: 0xFF00, usage: 9) {
            if IOHIDDeviceOpen(dev, IOOptionBits(kIOHIDOptionsTypeNone)) == kIOReturnSuccess {
                gyroDevice = dev
                caps.hasGyroscope = true
                gyroBuffer.withUnsafeMutableBufferPointer { buf in
                    guard let base = buf.baseAddress else { return }
                    IOHIDDeviceRegisterInputReportCallback(
                        dev,
                        base,
                        buf.count,
                        gyroReportCallback,
                        context
                    )
                }
                IOHIDDeviceScheduleWithRunLoop(dev, rl, CFRunLoopMode.defaultMode.rawValue)
            }
        }

        // 4. Open lid-angle HID device (optional bonus sensor)
        if let dev = Self.createHIDDevice(usagePage: 0x20, usage: 138) {
            if IOHIDDeviceOpen(dev, IOOptionBits(kIOHIDOptionsTypeNone)) == kIOReturnSuccess {
                lidDevice = dev
                caps.hasLidAngleSensor = true
                pollLidAngle()
            }
        }

        if caps.hasAccelerometer {
            var extras: [String] = []
            if caps.hasGyroscope { extras.append("Gyro") }
            if caps.hasLidAngleSensor { extras.append("Lid Sensor") }
            caps.statusMessage = extras.isEmpty
                ? "Internal Accelerometer Ready"
                : "Accelerometer + \(extras.joined(separator: " + ")) Ready"
        } else {
            caps.statusMessage = "Internal accelerometer unavailable (Apple Silicon MacBook required)."
        }

        capabilities = caps
        let cb = onCapabilities
        DispatchQueue.main.async {
            cb?(caps)
        }
    }

    private func teardownDevices() {
        if let dev = accelDevice {
            if let rl = CFRunLoopGetCurrent() {
                IOHIDDeviceUnscheduleFromRunLoop(dev, rl, CFRunLoopMode.defaultMode.rawValue)
            }
            IOHIDDeviceClose(dev, IOOptionBits(kIOHIDOptionsTypeNone))
            accelDevice = nil
        }
        if let dev = gyroDevice {
            if let rl = CFRunLoopGetCurrent() {
                IOHIDDeviceUnscheduleFromRunLoop(dev, rl, CFRunLoopMode.defaultMode.rawValue)
            }
            IOHIDDeviceClose(dev, IOOptionBits(kIOHIDOptionsTypeNone))
            gyroDevice = nil
        }
        if let dev = lidDevice {
            IOHIDDeviceClose(dev, IOOptionBits(kIOHIDOptionsTypeNone))
            lidDevice = nil
        }
        if accelDriverService != 0 {
            // Reset ReportInterval to 0 so macOS can idle the SPU sensor cleanly
            IORegistryEntrySetCFProperty(accelDriverService, "ReportInterval" as CFString, 0 as CFNumber)
            IOObjectRelease(accelDriverService)
            accelDriverService = 0
        }
        if gyroDriverService != 0 {
            IORegistryEntrySetCFProperty(gyroDriverService, "ReportInterval" as CFString, 0 as CFNumber)
            IOObjectRelease(gyroDriverService)
            gyroDriverService = 0
        }
    }

    private var lidPollCounter = 0

    private func periodicTick() {
        lidPollCounter += 1
        if lidPollCounter >= 5 { // ~200ms
            lidPollCounter = 0
            pollLidAngle()
        }
        emitSnapshotIfReady(force: true)
    }

    private func pollLidAngle() {
        guard let dev = lidDevice else { return }
        var report = [UInt8](repeating: 0, count: 8)
        var length = report.count
        let kr = IOHIDDeviceGetReport(dev, kIOHIDReportTypeFeature, 1, &report, &length)
        if kr == kIOReturnSuccess && length >= 3 {
            let angle = Double(UInt16(report[1]) | (UInt16(report[2]) << 8))
            lock.lock()
            lastLidAngle = angle
            lock.unlock()
        }
    }

    fileprivate func handleAccelSample(_ sample: Vector3D) {
        let now = CFAbsoluteTimeGetCurrent()

        lock.lock()
        lastAccel = sample
        sampleCounter += 1

        if !hasGravityBaseline {
            gravityEMA = sample
            hasGravityBaseline = true
        }

        // Compute instant high-pass deviation from smoothed gravity baseline
        let delta = (sample - gravityEMA).magnitude

        // Slowly adapt EMA only when not armed (when armed, keep baseline rock steady against slow moves)
        if referenceGravity == nil {
            let alpha = 0.04
            gravityEMA = Vector3D(
                x: gravityEMA.x + (sample.x - gravityEMA.x) * alpha,
                y: gravityEMA.y + (sample.y - gravityEMA.y) * alpha,
                z: gravityEMA.z + (sample.z - gravityEMA.z) * alpha
            )
        } else {
            // Very slow drift compensation only for tiny sub-noise fluctuations
            if delta < 0.008 {
                let alpha = 0.005
                gravityEMA = Vector3D(
                    x: gravityEMA.x + (sample.x - gravityEMA.x) * alpha,
                    y: gravityEMA.y + (sample.y - gravityEMA.y) * alpha,
                    z: gravityEMA.z + (sample.z - gravityEMA.z) * alpha
                )
            }
        }

        if isCalibrating {
            calibSum = calibSum + sample
            calibCount += 1
            if delta > calibNoiseMax { calibNoiseMax = delta }
        }

        let tilt: Double
        if let ref = referenceGravity {
            tilt = sample.angleDegrees(to: ref)
        } else {
            tilt = 0
        }

        if delta > windowPeakDeltaG { windowPeakDeltaG = delta }
        if tilt > windowPeakTilt { windowPeakTilt = tilt }

        let elapsedRate = now - rateWindowStart
        if elapsedRate >= 1.0 {
            measuredRateHz = Double(sampleCounter) / elapsedRate
            sampleCounter = 0
            rateWindowStart = now
        }
        lock.unlock()

        emitSnapshotIfReady(force: false)
    }

    fileprivate func handleGyroSample(_ sample: Vector3D) {
        lock.lock()
        lastGyro = sample
        let mag = sample.magnitude
        if mag > windowPeakGyro {
            windowPeakGyro = mag
        }
        lock.unlock()
    }

    private func emitSnapshotIfReady(force: Bool) {
        let now = CFAbsoluteTimeGetCurrent()
        lock.lock()
        let dt = now - lastEmitTime
        guard force || dt >= 0.033 else { // ~30 Hz UI update
            lock.unlock()
            return
        }
        lastEmitTime = now

        let lidDelta: Double
        if let cur = lastLidAngle, let ref = referenceLidAngle {
            lidDelta = abs(cur - ref)
        } else {
            lidDelta = 0
        }

        let snapshot = MotionSnapshot(
            accel: lastAccel,
            gyro: lastGyro,
            deltaG: windowPeakDeltaG,
            tiltDegrees: windowPeakTilt,
            gyroDPS: windowPeakGyro,
            lidAngle: lastLidAngle,
            lidDeltaDegrees: lidDelta,
            sampleRateHz: measuredRateHz,
            timestamp: now
        )

        windowPeakDeltaG = 0
        windowPeakTilt = 0
        windowPeakGyro = 0
        lock.unlock()

        let cb = onSnapshot
        DispatchQueue.main.async {
            cb?(snapshot)
        }
    }

    // MARK: - IOKit Helpers

    private struct SPUDeviceInfo {
        let usagePage: Int
        let usage: Int
    }

    private static func enumerateSPUDevices() -> [SPUDeviceInfo] {
        var result: [SPUDeviceInfo] = []
        var iter: io_iterator_t = 0
        guard IOServiceGetMatchingServices(kIOMainPortDefault, IOServiceMatching("AppleSPUHIDDevice"), &iter) == kIOReturnSuccess else {
            return result
        }
        defer { IOObjectRelease(iter) }
        while case let svc = IOIteratorNext(iter), svc != 0 {
            var props: Unmanaged<CFMutableDictionary>?
            if IORegistryEntryCreateCFProperties(svc, &props, kCFAllocatorDefault, 0) == kIOReturnSuccess,
               let dict = props?.takeRetainedValue() as? [String: Any] {
                let up = dict["PrimaryUsagePage"] as? Int ?? -1
                let u = dict["PrimaryUsage"] as? Int ?? -1
                result.append(SPUDeviceInfo(usagePage: up, usage: u))
            }
            IOObjectRelease(svc)
        }
        return result
    }

    private static func findDriver(usagePage: Int, usage: Int) -> io_service_t {
        var iter: io_iterator_t = 0
        guard IOServiceGetMatchingServices(kIOMainPortDefault, IOServiceMatching("AppleSPUHIDDriver"), &iter) == kIOReturnSuccess else {
            return 0
        }
        defer { IOObjectRelease(iter) }
        while case let svc = IOIteratorNext(iter), svc != 0 {
            var props: Unmanaged<CFMutableDictionary>?
            if IORegistryEntryCreateCFProperties(svc, &props, kCFAllocatorDefault, 0) == kIOReturnSuccess,
               let dict = props?.takeRetainedValue() as? [String: Any],
               (dict["PrimaryUsagePage"] as? Int) == usagePage,
               (dict["PrimaryUsage"] as? Int) == usage {
                return svc
            }
            IOObjectRelease(svc)
        }
        return 0
    }

    private static func createHIDDevice(usagePage: Int, usage: Int) -> IOHIDDevice? {
        var iter: io_iterator_t = 0
        guard IOServiceGetMatchingServices(kIOMainPortDefault, IOServiceMatching("AppleSPUHIDDevice"), &iter) == kIOReturnSuccess else {
            return nil
        }
        defer { IOObjectRelease(iter) }
        while case let svc = IOIteratorNext(iter), svc != 0 {
            var props: Unmanaged<CFMutableDictionary>?
            if IORegistryEntryCreateCFProperties(svc, &props, kCFAllocatorDefault, 0) == kIOReturnSuccess,
               let dict = props?.takeRetainedValue() as? [String: Any],
               (dict["PrimaryUsagePage"] as? Int) == usagePage,
               (dict["PrimaryUsage"] as? Int) == usage {
                let device = IOHIDDeviceCreate(kCFAllocatorDefault, svc)
                IOObjectRelease(svc)
                return device
            }
            IOObjectRelease(svc)
        }
        return nil
    }
}

// MARK: - C-compatible IOHID Report Callbacks

private let accelReportCallback: IOHIDReportCallback = { context, result, _, _, _, report, reportLength in
    guard result == kIOReturnSuccess, reportLength >= 18, let context else { return }
    let raw = UnsafeRawPointer(report)
    let x = Double(Int32(littleEndian: raw.loadUnaligned(fromByteOffset: 6, as: Int32.self))) / 65536.0
    let y = Double(Int32(littleEndian: raw.loadUnaligned(fromByteOffset: 10, as: Int32.self))) / 65536.0
    let z = Double(Int32(littleEndian: raw.loadUnaligned(fromByteOffset: 14, as: Int32.self))) / 65536.0
    let manager = Unmanaged<MotionSensorManager>.fromOpaque(context).takeUnretainedValue()
    manager.handleAccelSample(Vector3D(x: x, y: y, z: z))
}

private let gyroReportCallback: IOHIDReportCallback = { context, result, _, _, _, report, reportLength in
    guard result == kIOReturnSuccess, reportLength >= 18, let context else { return }
    let raw = UnsafeRawPointer(report)
    let x = Double(Int32(littleEndian: raw.loadUnaligned(fromByteOffset: 6, as: Int32.self))) / 65536.0
    let y = Double(Int32(littleEndian: raw.loadUnaligned(fromByteOffset: 10, as: Int32.self))) / 65536.0
    let z = Double(Int32(littleEndian: raw.loadUnaligned(fromByteOffset: 14, as: Int32.self))) / 65536.0
    let manager = Unmanaged<MotionSensorManager>.fromOpaque(context).takeUnretainedValue()
    manager.handleGyroSample(Vector3D(x: x, y: y, z: z))
}
