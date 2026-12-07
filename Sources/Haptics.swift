import Darwin
import Foundation

// MultitouchSupport bridge and 96-byte touch record layout adapted from
// Cody Collier's nospeaker. See LICENSE-NOSPEAKER.
final class HapticEngine: @unchecked Sendable {
    private typealias CreateList = @convention(c) () -> Unmanaged<CFArray>?
    private typealias GetID = @convention(c) (UnsafeMutableRawPointer, UnsafeMutablePointer<UInt64>) -> Int32
    private typealias BuiltIn = @convention(c) (UnsafeMutableRawPointer) -> Bool
    private typealias CreateMotor = @convention(c) (UInt64) -> Unmanaged<CFTypeRef>?
    private typealias MotorOperation = @convention(c) (CFTypeRef) -> Int32
    private typealias CreateWave = @convention(c) (CFDictionary, Int32) -> UnsafeMutableRawPointer?
    private typealias PlayWave = @convention(c) (UnsafeMutableRawPointer, UnsafeMutableRawPointer, UInt32, Float, Float) -> Int32
    private typealias TouchCallback = @convention(c) (UnsafeMutableRawPointer?, UnsafeMutableRawPointer?, Int32, Double, Int32) -> Int32
    private typealias RegisterTouch = @convention(c) (UnsafeMutableRawPointer, TouchCallback) -> Void
    private typealias StartTouch = @convention(c) (UnsafeMutableRawPointer, Int32) -> Void
    private typealias StopTouch = @convention(c) (UnsafeMutableRawPointer) -> Void

    private static let touchLock = NSLock()
    private static var contactDown = false
    private static var downAt: UInt64?
    private static var taps: [UInt64] = []
    private static let touchCallback: TouchCallback = { _, data, count, _, _ in
        var down = false
        if let data, count > 0, count <= 32 {
            for index in 0..<Int(count) {
                let state = data.load(fromByteOffset: index * 96 + 20, as: Int32.self)
                if (3...5).contains(state) {
                    down = true
                    break
                }
            }
        }
        let time = DispatchTime.now().uptimeNanoseconds
        touchLock.lock()
        defer { touchLock.unlock() }
        if down && !contactDown {
            downAt = time
        } else if !down && contactDown, let began = downAt {
            if time - began <= 175_000_000, taps.count < 64 { taps.append(began) }
            downAt = nil
        }
        contactDown = down
        return 0
    }

    private struct Pulse {
        let tones: [(hz: Double, gain: Double)]
        let ms: Int
        let strength: Double

        init(_ hz: Double, _ ms: Int, _ strength: Double = 1, overtone: Double? = nil) {
            tones = overtone.map { [(hz, 0.76), ($0, 0.24)] } ?? [(hz, 1)]
            self.ms = ms
            self.strength = strength
        }

        static func rest(_ ms: Int) -> Pulse { Pulse(0, ms, 0) }
    }

    private let framework = dlopen("/System/Library/PrivateFrameworks/MultitouchSupport.framework/MultitouchSupport", RTLD_NOW)
    private let queue = DispatchQueue(label: "app.knockback.trackpad", qos: .userInteractive)
    private let sequenceLock = NSLock()
    private var generation = 0
    private var list: CFArray?
    private var device: UnsafeMutableRawPointer?
    private var motor: CFTypeRef?
    private var pointer: UnsafeMutableRawPointer?
    private var listening = false
    private var lastProbe: TimeInterval = -100

    private func symbol<T>(_ name: String, as type: T.Type) -> T? {
        guard let framework, let pointer = dlsym(framework, name) else { return nil }
        return unsafeBitCast(pointer, to: type)
    }

    private func connect() -> Bool {
        if motor != nil { return true }
        let now = ProcessInfo.processInfo.systemUptime
        guard now - lastProbe >= 1 else { return false }
        lastProbe = now
        guard let create = symbol("MTDeviceCreateList", as: CreateList.self),
              let id = symbol("MTDeviceGetDeviceID", as: GetID.self),
              let createMotor = symbol("MTActuatorCreateFromDeviceID", as: CreateMotor.self),
              let open = symbol("MTActuatorOpen", as: MotorOperation.self),
              symbol("MTActuationCreateFromDictionary", as: CreateWave.self) != nil,
              symbol("MTActuationActuate", as: PlayWave.self) != nil,
              let devices = create()?.takeRetainedValue()
        else { return false }

        let builtIn = symbol("MTDeviceIsBuiltIn", as: BuiltIn.self)
        let available = (0..<CFArrayGetCount(devices)).compactMap { index -> (UnsafeMutableRawPointer, Bool)? in
            guard let raw = CFArrayGetValueAtIndex(devices, index) else { return nil }
            let candidate = UnsafeMutableRawPointer(mutating: raw)
            return (candidate, builtIn?(candidate) ?? false)
        }
        for (candidate, _) in available.sorted(by: { $0.1 && !$1.1 }) {
            var deviceID: UInt64 = 0
            guard id(candidate, &deviceID) == 0, let ref = createMotor(deviceID)?.takeRetainedValue(),
                  open(ref) == 0 else { continue }
            list = devices
            device = candidate
            motor = ref
            pointer = Unmanaged.passUnretained(ref as AnyObject).toOpaque()
            return true
        }
        return false
    }

    func probe() async -> Bool {
        await withCheckedContinuation { continuation in
            queue.async { continuation.resume(returning: self.connect()) }
        }
    }

    func listen(_ enabled: Bool) async -> Bool {
        await withCheckedContinuation { continuation in
            queue.async { continuation.resume(returning: self.setListening(enabled)) }
        }
    }

    private func setListening(_ enabled: Bool) -> Bool {
        guard listening != enabled else { return listening }
        if enabled {
            guard connect(), let device,
                  let register = symbol("MTRegisterContactFrameCallback", as: RegisterTouch.self),
                  let start = symbol("MTDeviceStart", as: StartTouch.self),
                  symbol("MTUnregisterContactFrameCallback", as: RegisterTouch.self) != nil,
                  symbol("MTDeviceStop", as: StopTouch.self) != nil else { return false }
            Self.touchLock.withLock {
                Self.contactDown = false
                Self.downAt = nil
                Self.taps.removeAll()
            }
            register(device, Self.touchCallback)
            start(device, 0)
        } else if let device {
            symbol("MTUnregisterContactFrameCallback", as: RegisterTouch.self)?(device, Self.touchCallback)
            symbol("MTDeviceStop", as: StopTouch.self)?(device)
        }
        listening = enabled
        return listening
    }

    func drainTaps() -> [UInt64] {
        Self.touchLock.withLock {
            let taps = Self.taps
            Self.taps.removeAll()
            return taps
        }
    }

    func cancel() {
        sequenceLock.withLock { generation += 1 }
    }

    func close() {
        cancel()
        queue.async {
            _ = self.setListening(false)
            if let motor = self.motor { _ = self.symbol("MTActuatorClose", as: MotorOperation.self)?(motor) }
            self.motor = nil
            self.pointer = nil
            self.device = nil
            self.list = nil
            self.lastProbe = -100
        }
    }

    @discardableResult
    func play(_ profile: AlertProfile, rhythm: Rhythm? = nil) async -> Bool {
        let token = sequenceLock.withLock {
            generation += 1
            return generation
        }
        return await withCheckedContinuation { continuation in
            queue.async { continuation.resume(returning: self.render(profile, rhythm: rhythm, token: token)) }
        }
    }

    private func render(_ profile: AlertProfile, rhythm: Rhythm?, token: Int) -> Bool {
        if profile.sound == .off && profile.vibration == .off { return true }
        guard current(token), connect(), let pointer,
              let create = symbol("MTActuationCreateFromDictionary", as: CreateWave.self),
              let play = symbol("MTActuationActuate", as: PlayWave.self) else { return false }
        let level = min(1, max(0, profile.strength))
        let start = DispatchTime.now().uptimeNanoseconds
        var played = false

        func run(_ pulse: Pulse, at offset: Int) {
            guard current(token) else { return }
            let target = start + UInt64(offset) * 1_000_000
            wait(for: target, token: token)
            guard current(token), pulse.strength > 0, level > 0 else { return }
            let wave: [String: Any] = [
                "BaseWaveform": ["Type": "Gaussian", "Amplitude": 0.0, "DurationMS": pulse.ms],
                "Tones": pulse.tones.map {
                    ["Type": "Sine", "Amplitude": $0.gain, "DurationMS": pulse.ms,
                     "DelayMS": 0.0, "FrequencykHz": $0.hz / 1_000]
                }
            ]
            guard let actuation = create(wave as CFDictionary, 0) else { return }
            let result = play(actuation, pointer, 0, Float(level * pulse.strength), 0)
            Unmanaged<AnyObject>.fromOpaque(actuation).release()
            played = played || result == 0
        }

        if let rhythm {
            let hit = accent(profile)
            for offset in rhythm.offsets where current(token) { run(hit, at: offset) }
            wait(for: start + UInt64((rhythm.offsets.last ?? 0) + hit.ms) * 1_000_000, token: token)
        } else {
            var offset = 0
            let pulses = melody(profile.sound) + vibration(profile.vibration)
            for pulse in pulses where current(token) {
                run(pulse, at: offset)
                offset += pulse.ms
            }
            wait(for: start + UInt64(offset) * 1_000_000, token: token)
        }
        if !played, level > 0, current(token) {
            _ = setListening(false)
            if let motor { _ = symbol("MTActuatorClose", as: MotorOperation.self)?(motor) }
            motor = nil
            self.pointer = nil
            device = nil
            list = nil
        }
        return played || level == 0 || !current(token)
    }

    private func current(_ token: Int) -> Bool {
        sequenceLock.withLock { token == generation }
    }

    private func wait(for time: UInt64, token: Int) {
        while current(token) {
            let now = DispatchTime.now().uptimeNanoseconds
            guard now < time else { return }
            let remaining = time - now
            if remaining > 250_000 { usleep(useconds_t(min((remaining - 200_000) / 1_000, 5_000))) }
        }
    }

    private func accent(_ profile: AlertProfile) -> Pulse {
        let tone: Double? = switch profile.sound {
        case .off: nil
        case .knock: 950
        case .droid: 1_930
        case .coin: 1_570
        case .sonar: 1_480
        case .glass: 1_175
        }
        let low: Double? = switch profile.vibration {
        case .off: nil
        case .single: 165
        case .double: 220
        case .heartbeat: 135
        case .triplet: 255
        case .rumble: 105
        }
        if let tone { return Pulse(tone, 31, 0.95, overtone: low) }
        return Pulse(low ?? 165, 31, 0.98)
    }

    private func melody(_ effect: SoundEffect) -> [Pulse] {
        switch effect {
        case .off: []
        case .knock: [Pulse(960, 28, overtone: 465)]
        case .droid: [Pulse(920, 35), Pulse(1_460, 35), Pulse(2_250, 55), .rest(45), Pulse(1_830, 34), Pulse(1_100, 50)]
        case .coin: [Pulse(990, 75), Pulse(1_320, 145, overtone: 1_980)]
        case .sonar: [Pulse(1_480, 88), .rest(85), Pulse(1_480, 68, 0.48), .rest(84), Pulse(1_480, 55, 0.23)]
        case .glass: [Pulse(880, 55), Pulse(1_110, 55), Pulse(1_320, 55), Pulse(1_760, 170, overtone: 2_640)]
        }
    }

    private func vibration(_ effect: VibrationEffect) -> [Pulse] {
        switch effect {
        case .off: []
        case .single: [Pulse(165, 50)]
        case .double: [Pulse(220, 45), .rest(95), Pulse(220, 45)]
        case .heartbeat: [Pulse(135, 67), .rest(65), Pulse(150, 52, 0.78), .rest(190), Pulse(135, 67), .rest(65), Pulse(150, 52, 0.78)]
        case .triplet: [Pulse(255, 36), .rest(70), Pulse(255, 36), .rest(70), Pulse(255, 55)]
        case .rumble: [Pulse(105, 75, 0.6), Pulse(125, 80, 0.86), Pulse(148, 75), Pulse(125, 75, 0.55)]
        }
    }
}
